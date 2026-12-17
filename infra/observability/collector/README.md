# Collector backends

`../otel-collector.yaml` is the base: it receives OTLP from every service, removes card numbers, card
security codes, authorisation headers and email addresses, and sends traces to Tempo. That is the default
backend (the open-source stack), and the one used locally and in CI.

To send to a cloud's own monitoring service instead, start the collector with the base and one file from
this folder. The second file replaces the exporters and adds a metrics pipeline; the redaction stays.

| File | Traces | Metrics | Needs |
| --- | --- | --- | --- |
| `aws.yaml` | AWS X-Ray | CloudWatch (EMF) | `AWS_REGION`, IAM role |
| `azure.yaml` | Application Insights | Azure Monitor | `APPLICATIONINSIGHTS_CONNECTION_STRING` |
| `gcp.yaml` | Cloud Trace | Managed Service for Prometheus | `GOOGLE_CLOUD_PROJECT`, service account |
| `oci.yaml` | OCI APM | OCI APM | `OCI_APM_ENDPOINT`, `OCI_APM_DATA_KEY` |

```
otelcol-contrib --config=otel-collector.yaml --config=collector/gcp.yaml
```

Services send metrics to the collector only when `PBP_METRICS_OTLP=true`; otherwise Prometheus scrapes
them as before. Turn it on where the backend has no Prometheus scrape (the four files above).

Every signal carries `pbp.market` and, when `PBP_BANK_CODE` is set, `pbp.bank` (resource attributes on
traces, `market` and `bank` tags on metrics); spans also carry `pbp.journey` (ONB, PAY, CRD, TXN, CUS or
REC) next to `pbp.correlation_id`. Any backend can slice by them.

## Tail sampling

The base keeps every trace that failed or took at least `PBP_TRACE_SLOW_MS` (default 2000), and
`PBP_TRACE_KEEP_PERCENT` of the healthy ones (default 100, so locally and in CI nothing is dropped). The decision
waits 10 s for the rest of the trace. In production set `PBP_TRACE_KEEP_PERCENT` to 10 or lower, and set the
services' `PBP_TRACE_SAMPLING` to `1.0`: if services sample at source, a failed trace can be dropped before the
collector ever sees it.

All spans of a trace must reach the same collector. One replica is enough to start; past that, put a
load-balancing tier in front (the `loadbalancing` exporter, routed by trace ID).

`test_tail_sampling.sh` proves it: with healthy traces at 0%, it sends a healthy, a failed and a slow trace and
checks that only the failed and the slow one come out. CI runs it.

## On Kubernetes

The cluster's collector comes from the upstream `opentelemetry-collector` chart. To run this configuration
there, load it into a ConfigMap and point the chart at it:

```
kubectl -n observability create configmap pbp-otel-collector \
  --from-file=relay=infra/observability/otel-collector.yaml --dry-run=client -o yaml | kubectl apply -f -
helm upgrade --install otel-collector open-telemetry/opentelemetry-collector -n observability \
  --set mode=deployment --set replicaCount=1 --set image.repository=otel/opentelemetry-collector-contrib \
  --set configMap.create=false --set configMap.existingName=pbp-otel-collector \
  --set extraEnvs[0].name=PBP_TRACE_KEEP_PERCENT --set-string extraEnvs[0].value=10
```

Then set `PBP_TRACE_SAMPLING: "1.0"` in `deploy/helm/pbp/values.yaml`. Not yet run against a cluster.

## Reference deployments per cloud (Terraform)

What each cloud needs for its own monitoring service, in `infra/terraform/<cloud>`. Off by default; written
and validated in CI, never applied without sign-off.

| Cloud | Switch | What Terraform provides | Collector settings from `terraform output` |
| --- | --- | --- | --- |
| AWS | `o11y_native_backend = true` | CloudWatch metrics log group (`o11y_retention_days`), IAM role through EKS Pod Identity for `observability/otel-collector` | `PBP_EMF_LOG_GROUP` = `metrics_log_group`; `AWS_REGION` |
| Azure | always there | Application Insights on the Log Analytics workspace (`platform.tf`) | `APPLICATIONINSIGHTS_CONNECTION_STRING` = `appinsights_connection_string` |
| Google Cloud | `o11y_native_backend = true` | Cloud Trace and Monitoring APIs, a collector service account through Workload Identity, the journey SLO dashboard | Annotate the collector's service account with `otel_collector_service_account`; Helm `observability.googleManagedPrometheus.enabled=true` |
| OCI | always there | APM domain (`platform.tf`) | `OCI_APM_ENDPOINT` = `apm_data_upload_endpoint`; `OCI_APM_DATA_KEY` from the APM domain |

The open-source stack (the default) needs no cloud resources beyond the cluster.
