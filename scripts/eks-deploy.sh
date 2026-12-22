#!/usr/bin/env bash
# Збирає образ, пушить у ECR і деплоїть overlay eks.
# Потрібно: terraform apply у terraform/eks уже виконано, aws cli, docker, kubectl.
set -euo pipefail
cd "$(dirname "$0")/.."
TAG="${TAG:-v1}"
REGION="${REGION:-eu-central-1}"
REPO=$(terraform -chdir=terraform/eks output -raw ecr_repository_url)
CLUSTER=$(terraform -chdir=terraform/eks output -raw cluster_name)

aws eks update-kubeconfig --region "$REGION" --name "$CLUSTER"
aws ecr get-login-password --region "$REGION" | docker login --username AWS --password-stdin "${REPO%%/*}"

docker build --platform linux/amd64 -t "${REPO}:${TAG}" app/
docker push "${REPO}:${TAG}"

# metrics-server для HPA
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml

# підставляємо реальний образ у копію overlay, не змінюючи файли в репо
TMP=$(mktemp -d)
cp -r k8s "$TMP/"
sed -i "s|newName: .*|newName: ${REPO}|; s|newTag: .*|newTag: ${TAG}|" "$TMP/k8s/overlays/eks/kustomization.yaml"
kubectl apply -k "$TMP/k8s/overlays/eks"
kubectl -n ml-serving rollout status deployment/iris-api --timeout=300s
kubectl -n ml-serving get svc iris-api
