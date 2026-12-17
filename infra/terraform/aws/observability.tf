# ---------- SBP-O11y on AWS's own monitoring (off by default) ----------
# The reference deployment for a bank that wants AWS X-Ray and CloudWatch instead of the in-cluster open-source
# stack (infra/observability/collector/aws.yaml). With o11y_native_backend = true this adds:
#   - the CloudWatch log group the collector writes metrics to (Embedded Metric Format), with its retention;
#   - an IAM role for the OpenTelemetry Collector (X-Ray writes, writes to that log group only), given to the
#     Kubernetes service account observability/otel-collector through EKS Pod Identity.
# Set the collector's PBP_EMF_LOG_GROUP to the output metrics_log_group.
# Written and validated only; never applied without sign-off. Off, it changes nothing in an existing plan.

resource "aws_cloudwatch_log_group" "metrics" {
  count             = var.o11y_native_backend ? 1 : 0
  name              = "/sbp/${var.env}/metrics"
  retention_in_days = var.o11y_retention_days
}

resource "aws_iam_role" "otel_collector" {
  count              = var.o11y_native_backend ? 1 : 0
  name               = "${local.name}-otel-collector"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume.json
}

data "aws_iam_policy_document" "otel_collector" {
  count = var.o11y_native_backend ? 1 : 0
  statement {
    actions   = ["xray:PutTraceSegments", "xray:PutTelemetryRecords", "xray:GetSamplingRules", "xray:GetSamplingTargets"]
    resources = ["*"] # X-Ray has no resource-level permissions for these actions
  }
  statement {
    actions   = ["logs:CreateLogStream", "logs:PutLogEvents", "logs:DescribeLogStreams"]
    resources = ["${aws_cloudwatch_log_group.metrics[0].arn}:*"]
  }
}

resource "aws_iam_role_policy" "otel_collector" {
  count  = var.o11y_native_backend ? 1 : 0
  role   = aws_iam_role.otel_collector[0].id
  policy = data.aws_iam_policy_document.otel_collector[0].json
}

resource "aws_eks_pod_identity_association" "otel_collector" {
  count           = var.o11y_native_backend ? 1 : 0
  cluster_name    = aws_eks_cluster.eks.name
  namespace       = "observability"
  service_account = "otel-collector"
  role_arn        = aws_iam_role.otel_collector[0].arn
}
