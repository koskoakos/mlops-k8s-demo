variable "kubeconfig_path" {
  type    = string
  default = "~/.kube/config"
}

variable "kube_context" {
  type    = string
  default = "kind-mlops" # kind create cluster --name mlops
}

variable "argocd_chart_version" {
  type    = string
  default = "10.20.13" # на слайді 33 - 5.45.0 (2023); зараз це ArgoCD v3.6
}

variable "config_repo_url" {
  description = "SSH-адреса GitOps-репо, напр. git@github.com:oleksii/mlops-gitops-config.git"
  type        = string
}

variable "repo_ssh_private_key_path" {
  description = "Приватний deploy key цього репо (публічну частину додати в GitHub: Settings -> Deploy keys). Порожньо = репо публічне, секрет не створюється"
  type        = string
  default     = ""
}
