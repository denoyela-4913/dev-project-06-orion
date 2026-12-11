variable "environment" {
  description = "production ou staging : espace de noms microcrm-<environment> et valeurs du chart."
  type        = string
  default     = "production"

  validation {
    condition     = contains(["staging", "production"], var.environment)
    error_message = "environment : staging ou production."
  }
}

variable "kubeconfig_path" {
  type    = string
  default = "~/.kube/config"
}

variable "kube_context" {
  description = "null : le contexte courant du fichier."
  type        = string
  default     = null
}

variable "image_tag" {
  description = "Version des images à déployer (obligatoire)."
  type        = string
}

variable "image_digests" {
  description = "Empreintes sha256 des images (images-digests.env d'une release)."
  type = object({
    back  = string
    front = string
  })
  default = { back = "", front = "" }
}

variable "image_repository_prefix" {
  type    = string
  default = ""
}

variable "public_url" {
  description = "Origine du navigateur : l'application n'est atteinte que par `kubectl port-forward` sur ce port."
  type        = string
  default     = "http://localhost:18080"
}

variable "storage_provisioner" {
  description = "Pilote des volumes. EBS sur EKS ; k8s.io/minikube-hostpath pour la répétition sur minikube."
  type        = string
  default     = "ebs.csi.aws.com"
}
