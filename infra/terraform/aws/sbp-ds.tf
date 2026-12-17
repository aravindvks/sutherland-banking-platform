# Steps that used to need a person after `terraform apply`, now part of the plan the approver reads
# (SBP Deployment Services: as few manual steps as possible).

# ---------- Cluster access: who may administer the cluster (the EKS API endpoint is private) ----------

resource "aws_eks_access_entry" "admin" {
  for_each      = toset(var.cluster_admin_arns)
  cluster_name  = aws_eks_cluster.eks.name
  principal_arn = each.key
}

resource "aws_eks_access_policy_association" "admin" {
  for_each      = toset(var.cluster_admin_arns)
  cluster_name  = aws_eks_cluster.eks.name
  principal_arn = each.key
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"
  access_scope {
    type = "cluster"
  }
  depends_on = [aws_eks_access_entry.admin]
}

# ---------- AWS Load Balancer Controller: makes the web ALB and the card-entry NLB from the chart ----------
# Its IAM policy is the one published with controller v3.8.0 (chart 3.8.0); refresh the file with the chart.

resource "aws_iam_policy" "lb_controller" {
  name   = "${local.name}-lb-controller"
  policy = file("${path.module}/lb-controller-iam-policy.json")
}

resource "aws_iam_role" "lb_controller" {
  name               = "${local.name}-lb-controller"
  assume_role_policy = data.aws_iam_policy_document.pod_identity_assume.json
}

resource "aws_iam_role_policy_attachment" "lb_controller" {
  role       = aws_iam_role.lb_controller.name
  policy_arn = aws_iam_policy.lb_controller.arn
}

resource "aws_eks_pod_identity_association" "lb_controller" {
  cluster_name    = aws_eks_cluster.eks.name
  namespace       = "kube-system"
  service_account = "aws-load-balancer-controller"
  role_arn        = aws_iam_role.lb_controller.arn
}

# ---------- TLS certificates (ACM), validated through Route 53 ----------
# Only when the host names' zone is in Route 53 in this account (route53_zone_id). Otherwise request and validate
# the certificates by hand (runbook 03, section 9) and give their ARNs to SBP-DS.

locals {
  acm_hosts = var.route53_zone_id == "" ? {} : {
    for k, h in { web = var.web_hostname, ehi = var.ehi_hostname } : k => h if h != ""
  }
}

resource "aws_acm_certificate" "host" {
  for_each          = local.acm_hosts
  domain_name       = each.value
  validation_method = "DNS"
  lifecycle {
    create_before_destroy = true
  }
}

resource "aws_route53_record" "acm_validation" {
  for_each = local.acm_hosts
  zone_id  = var.route53_zone_id
  name     = one(aws_acm_certificate.host[each.key].domain_validation_options).resource_record_name
  type     = one(aws_acm_certificate.host[each.key].domain_validation_options).resource_record_type
  records  = [one(aws_acm_certificate.host[each.key].domain_validation_options).resource_record_value]
  ttl      = 300
}

resource "aws_acm_certificate_validation" "host" {
  for_each                = local.acm_hosts
  certificate_arn         = aws_acm_certificate.host[each.key].arn
  validation_record_fqdns = [aws_route53_record.acm_validation[each.key].fqdn]
}
