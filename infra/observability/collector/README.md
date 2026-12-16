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
