#!/usr/bin/env bash
# Повний старт GitOps-демо на kind (тема 7). ~10 хв, більшість часу - образи і kube-prometheus-stack.
#   CONFIG_REPO_URL=git@github.com:<owner>/mlops-gitops-config.git ./scripts/gitops-up.sh
# Потрібно: docker, kind, kubectl, terraform >= 1.5. Docker Desktop: >= 8 ГБ RAM, 4 CPU.
set -euo pipefail
cd "$(dirname "$0")/.."
CONFIG_REPO_URL="${CONFIG_REPO_URL:?вкажіть CONFIG_REPO_URL=git@github.com:<owner>/mlops-gitops-config.git}"
KEY="${KEY:-$HOME/.ssh/argocd_deploy_key}"

kind get clusters | grep -qx mlops || kind create cluster --config kind/kind-config.yaml

# Стартові образи v1 локально (CI потім переведе детектор на ghcr.io)
docker build -t onnx-detector:v1 app-detector/
docker build -t iris-api:v1 app/
kind load docker-image onnx-detector:v1 iris-api:v1 --name mlops

# ArgoCD + repo-creds + root app-of-apps
KEYVAR=""
[ -f "$KEY" ] && KEYVAR="-var=repo_ssh_private_key_path=$KEY"
terraform -chdir=gitops/terraform init -input=false
terraform -chdir=gitops/terraform apply -auto-approve -input=false \
  -var="config_repo_url=$CONFIG_REPO_URL" $KEYVAR

echo "Чекаю, поки ArgoCD розгорне платформу і застосунки (до 10 хв)..."
for app in kube-prometheus-stack argo-rollouts dashboards detector iris mlflow; do
  until kubectl -n argocd get application "$app" >/dev/null 2>&1; do sleep 5; done
  kubectl -n argocd wait application "$app" --for=jsonpath='{.status.health.status}'=Healthy --timeout=600s
done
kubectl -n argocd get applications
echo
echo "ArgoCD:   kubectl -n argocd port-forward svc/argocd-server 8080:80"
echo "          пароль: kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' | base64 -d"
echo "Grafana:  kubectl -n monitoring port-forward svc/kube-prometheus-stack-grafana 3000:80   (admin/admin)"
echo "Rollouts: kubectl -n argo-rollouts port-forward svc/argo-rollouts-dashboard 3100:3100"
echo "Трафік:   ./scripts/traffic.sh start"
