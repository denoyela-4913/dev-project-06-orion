variable "environment" {
  description = "dev ou staging : espace de noms microcrm-<environment> et valeurs du chart."
  type        = string

  validation {
    condition     = contains(["dev", "staging"], var.environment)
    error_message = "Environnement attendu : dev ou staging."
  }
}

variable "quota" {
  description = "Plafonds de l'espace de noms. null : ceux de la production."
  type = object({
    pods            = number
    requests_cpu    = string
    requests_memory = string
    limits_memory   = string
    storage         = string
  })
  default = null # celui du module
}

variable "kubeconfig_path" {
  description = "Fichier kubeconfig du cluster visé."
  type        = string
  default     = "~/.kube/config"
}

variable "kube_context" {
  description = "Contexte kubectl à utiliser. null : le contexte courant du fichier."
  type        = string
  default     = null
}

variable "image_tag" {
  description = "Version des images à déployer (obligatoire)."
  type        = string
}

variable "image_digests" {
  description = "Empreintes sha256 des images (images-digests.env d'une release). Vides : désignées par image_tag."
  type = object({
    back  = string
    front = string
  })
  default = { back = "", front = "" }
}

variable "image_repository_prefix" {
  description = "Préfixe du registre avec le « / » final. Vide : images déjà présentes dans le cluster."
  type        = string
  default     = ""
}

variable "image_pull_secrets" {
  description = "Secrets existants pour lire un registre privé."
  type        = list(string)
  default     = []
}

variable "public_url" {
  description = "Origine publique du front. Vide : valeur du chart pour l'environnement."
  type        = string
  default     = ""
}

variable "ingress_host" {
  description = "Domaine servi par l'ingress. Vide : pas d'ingress."
  type        = string
  default     = ""
}
