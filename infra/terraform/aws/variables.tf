# Sutherland Banking Platform — AWS UK cell. Same shape as the OCI cell (infra/terraform/oci):
# the application images and Helm chart do not change; only this module and values-aws.yaml do.

variable "region" {
  description = "AWS region. The UK cell runs in Europe (London)."
  type        = string
  default     = "eu-west-2"
}

variable "env" {
  description = "Environment name: dev, test or demo. Used in names and the Temporal namespace (pbp-<env>)."
  type        = string
  default     = "dev"
}

variable "vpc_cidr" {
  type    = string
  default = "10.30.0.0/16"
}

variable "kubernetes_version" {
  type    = string
  default = "1.30"
}

variable "node_instance_type" {
  description = "4 vCPU / 16 GiB, the same size as the OCI E4.Flex workers."
  type        = string
  default     = "m6i.xlarge"
}

variable "node_count" {
  description = "Worker nodes, one per availability zone at least (the EHI responder spreads across zones)."
  type        = number
  default     = 3
}

variable "postgres_instance_class" {
  type    = string
  default = "db.m6g.large"
}

variable "postgres_password" {
  description = "Admin password for RDS PostgreSQL. Stored in Secrets Manager; never commit it."
  type        = string
  sensitive   = true
}

variable "kafka_password" {
  description = "SASL/SCRAM password for the services' MSK user. Stored in Secrets Manager."
  type        = string
  sensitive   = true
}

variable "webhook_secret" {
  description = "HMAC secret for vendor webhooks (LLD section 8)."
  type        = string
  sensitive   = true
}

variable "field_encryption_keys" {
  description = "Keys that encrypt identity numbers at sign-up, as kid:base64 of 32 random bytes (openssl rand -base64 32); new key first when rotating, e.g. k2:...,k1:.... Stored in the secret store; never commit it."
  type        = string
  sensitive   = true
}

variable "thredd_ehi_source_cidrs" {
  description = "Thredd's published egress ranges. Set the same list in values-aws.yaml (ehiLoadBalancer.sourceRanges): the EHI load balancer's security group admits only these."
  type        = list(string)
  default     = []
}

variable "services" {
  description = "Container image repositories in ECR."
  type        = list(string)
  default = [
    "bff", "orchestrator", "mapping-service", "ehi-responder", "essence-adapter", "thredd-adapter",
    "atfinity-adapter", "credit-adapter", "recon-service", "vendor-simulator", "web",
  ]
}

variable "o11y_native_backend" {
  description = "SBP-O11y on AWS X-Ray and CloudWatch instead of the in-cluster open-source stack (observability.tf)."
  type        = bool
  default     = false
}

variable "o11y_retention_days" {
  description = "How long CloudWatch keeps SBP-O11y metrics: set to what the market's regulation and the bank's audit policy require."
  type        = number
  default     = 90
}

variable "cluster_admin_arns" {
  description = "IAM role or user ARNs given cluster admin on EKS (access entries): the people and pipelines that run the SBP-DS bootstrap. For SSO, the role ARN, not the session ARN."
  type        = list(string)
  default     = []
}

variable "route53_zone_id" {
  description = "Route 53 hosted zone of web_hostname and ehi_hostname. Set it and Terraform requests and validates the ACM certificates; leave empty to do that by hand."
  type        = string
  default     = ""
}

variable "web_hostname" {
  description = "Host name of the web entry, e.g. bank-dev.example.co.uk (ACM certificate, with route53_zone_id)."
  type        = string
  default     = ""
}

variable "ehi_hostname" {
  description = "Host name of the card entry, e.g. ehi-dev.example.co.uk; empty without a card module (ACM certificate, with route53_zone_id)."
  type        = string
  default     = ""
}

variable "database_deletion_protection" {
  description = "Deletion protection on the PostgreSQL instance. Keep true for production; false lets a test environment be destroyed in one step."
  type        = bool
  default     = true
}

variable "archive_object_lock" {
  description = "7-year compliance-mode Object Lock on the archive bucket. Keep true for production (regulatory retention); false for a test environment, whose archive can then be deleted."
  type        = bool
  default     = true
}
