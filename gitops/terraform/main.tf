# Bootstrap: Terraform ставить лише те, без чого ArgoCD не запуститься.
# Усе інше (Prometheus/Grafana, Argo Rollouts, застосунки) - ArgoCD із Git (app-of-apps).
# Так курка-і-яйце розв'язується одним `terraform apply`, а далі джерело правди - Git.

# 1. ArgoCD (слайд 33)
resource "helm_release" "argocd" {
  name             = "argocd"
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = var.argocd_chart_version
  namespace        = "argocd"
  create_namespace = true
  values           = [file("${path.module}/argocd-values.yaml")]
  wait             = true
  timeout          = 600
}

# 2. Доступ до приватного репо (слайди 34-35).
# На слайдах це VaultSecret -> Secret. Тут той самий Secret, лише ключ береться з файлу.
# Мітка repo-creds = шаблон облікових даних для всіх репо з цим префіксом URL
# (secret-type: repository - для одного конкретного репо).
locals {
  repo_prefix = regex("^(git@[^:]+:[^/]+)/", var.config_repo_url)[0] # git@github.com:<owner>
}

resource "kubernetes_secret_v1" "repo_creds" {
  count = var.repo_ssh_private_key_path == "" ? 0 : 1
  metadata {
    name      = "github-repo-creds"
    namespace = "argocd"
    labels = {
      "argocd.argoproj.io/secret-type" = "repo-creds"
    }
  }
  data = {
    type          = "git"
    url           = local.repo_prefix
    sshPrivateKey = file(pathexpand(var.repo_ssh_private_key_path))
  }
  depends_on = [helm_release.argocd]
}

# 3. Кореневий Application (app-of-apps). Через чарт argocd-apps, а не kubernetes_manifest:
# kubernetes_manifest перевіряє CRD ще на plan, коли ArgoCD ще не встановлено.
resource "helm_release" "argocd_root" {
  name       = "argocd-root"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"
  namespace  = "argocd"
  values = [yamlencode({
    applications = {
      root = {
        namespace = "argocd"
        project   = "default"
        source = {
          repoURL        = var.config_repo_url
          targetRevision = "main"
          path           = "argocd-apps"
        }
        destination = {
          server    = "https://kubernetes.default.svc"
          namespace = "argocd"
        }
        syncPolicy = {
          automated = { prune = true, selfHeal = true }
        }
      }
    }
  })]
  depends_on = [helm_release.argocd, kubernetes_secret_v1.repo_creds]
}
