variable "region" {
  type    = string
  default = "eu-central-1"
}

variable "cluster_name" {
  type    = string
  default = "mlops-demo"
}

variable "kubernetes_version" {
  type        = string
  default     = "1.33"   # перевірте актуальні версії: aws eks describe-cluster-versions
}

variable "node_instance_type" {
  type    = string
  default = "t3.medium"
}
