resource "kubernetes_resource_quota_v1" "this" {
  metadata {
    name      = "environment-quota"
    namespace = kubernetes_namespace_v1.this.metadata[0].name
  }

  spec {
    hard = {
      pods               = var.quota.pods
      "requests.cpu"     = var.quota.requests_cpu
      "requests.memory"  = var.quota.requests_memory
      "limits.memory"    = var.quota.limits_memory
      "requests.storage" = var.quota.storage
    }
  }
}
