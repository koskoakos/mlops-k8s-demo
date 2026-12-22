#!/usr/bin/env bash
# Deploy key для доступу ArgoCD до приватного GitOps-репо (kind-замінник VaultSecret зі слайдів 34-35).
#   ./scripts/gitops-repo-key.sh git@github.com:<owner>/mlops-gitops-config.git
# 1) генерує ключ ~/.ssh/argocd_deploy_key (якщо його ще немає);
# 2) показує публічну частину: додати в GitHub -> репо -> Settings -> Deploy keys (read-only);
# 3) якщо ArgoCD вже стоїть - створює Secret з міткою repo-creds напряму (без Terraform).
set -euo pipefail
REPO_URL="${1:?usage: $0 git@github.com:<owner>/<repo>.git}"
KEY="${KEY:-$HOME/.ssh/argocd_deploy_key}"
PREFIX="${REPO_URL%/*}"          # git@github.com:<owner>  -> шаблон для всіх репо власника

[ -f "$KEY" ] || ssh-keygen -t ed25519 -N "" -C "argocd-kind" -f "$KEY" >/dev/null
echo "== Додайте цей ключ у GitHub: репо -> Settings -> Deploy keys -> Add (без write) =="
cat "$KEY.pub"
echo

if kubectl get ns argocd >/dev/null 2>&1; then
  kubectl -n argocd create secret generic github-repo-creds \
    --from-literal=type=git \
    --from-literal=url="$PREFIX" \
    --from-file=sshPrivateKey="$KEY" \
    --dry-run=client -o yaml \
  | kubectl label --local -f - argocd.argoproj.io/secret-type=repo-creds -o yaml \
  | kubectl apply -f -
  echo "Secret argocd/github-repo-creds (repo-creds для $PREFIX) створено."
else
  echo "ArgoCD ще не встановлено: передайте ключ у Terraform (repo_ssh_private_key_path = \"$KEY\")."
fi
