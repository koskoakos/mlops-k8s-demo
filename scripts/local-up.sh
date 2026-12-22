#!/usr/bin/env bash
# Підіймає локальний кластер kind, збирає образ і деплоїть сервіс.
# Потрібно: docker, kind, kubectl.
set -euo pipefail
cd "$(dirname "$0")/.."
TAG="${TAG:-v1}"

kind get clusters | grep -qx mlops || kind create cluster --config kind/kind-config.yaml

docker build -t "iris-api:${TAG}" app/
kind load docker-image "iris-api:${TAG}" --name mlops

# metrics-server потрібен для HPA (у kind - без перевірки TLS kubelet)
kubectl apply -f https://github.com/kubernetes-sigs/metrics-server/releases/latest/download/components.yaml
kubectl -n kube-system patch deployment metrics-server --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]' || true

kubectl apply -k k8s/overlays/local
kubectl -n ml-serving set image deployment/iris-api iris-api="iris-api:${TAG}"
kubectl -n ml-serving rollout status deployment/iris-api --timeout=180s
kubectl -n ml-serving get pods -o wide

echo
echo "Далі: kubectl -n ml-serving port-forward svc/iris-api 8080:80"
echo "      curl -s localhost:8080/predict -H 'Content-Type: application/json' -d '{\"instances\":[[5.1,3.5,1.4,0.2]]}'"
