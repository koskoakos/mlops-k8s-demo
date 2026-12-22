#!/usr/bin/env bash
# Нова версія моделі = новий образ: rolling update без даунтайму і відкат.
set -euo pipefail
cd "$(dirname "$0")/.."
docker build -t iris-api:v2 app/
kind load docker-image iris-api:v2 --name mlops
kubectl -n ml-serving patch configmap iris-config -p '{"data":{"MODEL_VERSION":"v2"}}'
kubectl -n ml-serving set image deployment/iris-api iris-api=iris-api:v2
kubectl -n ml-serving rollout status deployment/iris-api
kubectl -n ml-serving rollout history deployment/iris-api
echo "Відкат: kubectl -n ml-serving rollout undo deployment/iris-api"
