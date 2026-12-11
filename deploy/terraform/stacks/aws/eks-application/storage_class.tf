# EKS n'a pas de classe de stockage par défaut. Propre à AWS : kind et minikube ont la leur.
resource "kubernetes_storage_class_v1" "database" {
  metadata {
    name = "gp3"
  }

  storage_provisioner = "ebs.csi.aws.com"
  # Détruit avec la demande de volume : un disque gardé resterait facturé. Les données passent par la sauvegarde S3.
  reclaim_policy      = "Delete"
  volume_binding_mode = "WaitForFirstConsumer" # le volume naît dans la zone du nœud qui le monte
  parameters = {
    type      = "gp3"
    encrypted = "true"
  }
}
