# ---------- SBP-O11y on Google Cloud's own monitoring (off by default) ----------
# The reference deployment for a bank that wants Cloud Trace and Cloud Monitoring instead of the in-cluster
# open-source stack (infra/observability/collector/README.md). With o11y_native_backend = true this adds:
#   - a service account for the OpenTelemetry Collector (Cloud Trace writer, Monitoring metric writer), bound
#     through Workload Identity to the Kubernetes service account observability/otel-collector;
#   - the journey SLO dashboard, generated from the Grafana board (infra/observability/cloud-dashboards).
# Metrics reach Cloud Monitoring through Google Managed Prometheus (Helm observability.googleManagedPrometheus).
# Written and validated only; never applied without sign-off. Off, it changes nothing in an existing plan.

resource "google_project_service" "o11y" {
  for_each           = var.o11y_native_backend ? toset(["cloudtrace.googleapis.com", "monitoring.googleapis.com"]) : toset([])
  service            = each.key
  disable_on_destroy = false
}

resource "google_service_account" "otel_collector" {
  count        = var.o11y_native_backend ? 1 : 0
  account_id   = "${local.name}-otel"
  display_name = "${local.name} OpenTelemetry Collector"
}

resource "google_project_iam_member" "otel_collector" {
  for_each = var.o11y_native_backend ? toset(["roles/cloudtrace.agent", "roles/monitoring.metricWriter"]) : toset([])
  project  = var.project_id
  role     = each.key
  member   = "serviceAccount:${google_service_account.otel_collector[0].email}"
}

resource "google_service_account_iam_member" "otel_collector" {
  count              = var.o11y_native_backend ? 1 : 0
  service_account_id = google_service_account.otel_collector[0].name
  role               = "roles/iam.workloadIdentityUser"
  member             = "serviceAccount:${var.project_id}.svc.id.goog[observability/otel-collector]"
  depends_on         = [google_container_cluster.gke] # the workload identity pool exists once the cluster does
}

resource "google_monitoring_dashboard" "journeys" {
  count          = var.o11y_native_backend ? 1 : 0
  dashboard_json = file("${path.module}/../../observability/cloud-dashboards/gcp-journeys.json")
  depends_on     = [google_project_service.o11y]
}
