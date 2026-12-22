# GitOps-репо для демо теми 7 (ArgoCD)

Це **окреме** репо: тут лише бажаний стан кластера. Код і Dockerfile - у кодовому репо (`mlops-k8s-demo`).
CI кодового репо пушить сюди новий тег образу, ArgoCD бачить коміт і синхронізує кластер.

```
argocd-apps/                 # root app-of-apps дивиться сюди: один файл = один Application
  platform-kube-prometheus-stack.yaml   wave -2   Helm-чарт ззовні + values звідси (multiple sources)
  platform-argo-rollouts.yaml           wave -2   те саме
  platform-dashboards.yaml              wave -1   звичайна папка з YAML
  detector.yaml                         wave 0    Helm: локальний чарт charts/ml-service
  iris.yaml                             wave 0    Kustomize: apps/iris/overlays/kind
  mlflow.yaml                           wave 0    Helm-чарт ззовні + apps/mlflow/values.yaml
charts/ml-service/           # чарт із теми 6 + Rollout, AnalysisTemplate, PodMonitor
apps/detector/values.yaml    # ← це файл, який змінює CI і який ми редагуємо наживо
apps/iris/                   # base + overlays/kind (Kustomize)
apps/mlflow/values.yaml
platform/                    # values для Prometheus/Grafana і Argo Rollouts, дашборд
bootstrap/root-app.yaml      # root вручну, якщо без Terraform
```

Що варто показати в коді:

- `charts/ml-service/templates/rollout.yaml`: той самий pod template, що в Deployment, плюс `strategy.canary`.
- `charts/ml-service/templates/analysistemplate.yaml`: PromQL p95 лише для canary-подів (`rollouts_pod_template_hash`).
- `argocd-apps/mlflow.yaml`: `sources` з `ref: values` - чарт з одного репо, values з іншого.
- `argocd-apps/*.yaml`: анотація `argocd.argoproj.io/sync-wave` - спершу CRD платформи, потім застосунки.

Адреса репо в `argocd-apps/*.yaml` і `bootstrap/` - заглушка `YOUR_GH_USER`.
`scripts/gitops-init-config-repo.sh` у кодовому репо підставляє справжню і пушить.
