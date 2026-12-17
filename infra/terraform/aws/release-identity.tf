# SBP Deployment Services' release workflow: a role that GitHub Actions in the bank's environments repository
# assumes with OIDC (no stored keys) to push images and the packaged hub chart to this environment's ECR.
# Off until release_github_repository is set. Push only: it cannot read secrets, change the cluster or apply Terraform.

variable "release_github_repository" {
  description = "The bank's environments repository (owner/name) whose release workflow pushes to ECR. Empty: no release role."
  type        = string
  default     = ""
  validation {
    condition     = can(regex("^$|^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$", var.release_github_repository))
    error_message = "release_github_repository must be owner/name, or empty."
  }
}

variable "release_github_ref" {
  description = "The only branch whose workflows may push."
  type        = string
  default     = "refs/heads/main"
}

variable "github_oidc_provider_arn" {
  description = "An AWS account has one GitHub OIDC provider. If it already exists, give its ARN; empty: Terraform creates it."
  type        = string
  default     = ""
}

locals {
  release        = var.release_github_repository != ""
  github_oidc    = "token.actions.githubusercontent.com"
  github_oidc_id = local.release ? (var.github_oidc_provider_arn != "" ? var.github_oidc_provider_arn : aws_iam_openid_connect_provider.github[0].arn) : ""
}

resource "aws_iam_openid_connect_provider" "github" {
  count          = local.release && var.github_oidc_provider_arn == "" ? 1 : 0
  url            = "https://${local.github_oidc}"
  client_id_list = ["sts.amazonaws.com"]
}

resource "aws_iam_role" "release" {
  count = local.release ? 1 : 0
  name  = "${local.name}-sbp-release"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [{
      Effect    = "Allow"
      Principal = { Federated = local.github_oidc_id }
      Action    = "sts:AssumeRoleWithWebIdentity"
      Condition = {
        StringEquals = {
          "${local.github_oidc}:aud" = "sts.amazonaws.com"
          "${local.github_oidc}:sub" = "repo:${var.release_github_repository}:ref:${var.release_github_ref}"
        }
      }
    }]
  })
}

resource "aws_iam_role_policy" "release" {
  count = local.release ? 1 : 0
  name  = "push-images-and-chart"
  role  = aws_iam_role.release[0].id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      { Effect = "Allow", Action = "ecr:GetAuthorizationToken", Resource = "*" },
      {
        Effect = "Allow"
        Action = [
          "ecr:BatchCheckLayerAvailability", "ecr:BatchGetImage", "ecr:CompleteLayerUpload", "ecr:DescribeImages",
          "ecr:GetDownloadUrlForLayer", "ecr:InitiateLayerUpload", "ecr:PutImage", "ecr:UploadLayerPart",
        ]
        Resource = concat([for r in aws_ecr_repository.repo : r.arn], [aws_ecr_repository.charts.arn])
      },
      { Effect = "Allow", Action = ["kms:Decrypt", "kms:GenerateDataKey"], Resource = aws_kms_key.master.arn },
    ]
  })
}

output "release_role_arn" {
  description = "env.yaml ci.awsRoleArn: the role SBP-DS's release workflow assumes to push to ECR."
  value       = try(aws_iam_role.release[0].arn, null)
}
