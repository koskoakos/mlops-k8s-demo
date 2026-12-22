#!/usr/bin/env bash
# Запасний шлях без GitHub Actions (якщо на занятті падає інтернет або CI довго збирає arm64):
# те саме, що робить CI, але локально: збірка -> kind load -> коміт тегу в GitOps-репо.
#   CONFIG_DIR=~/src/mlops-gitops-config ./scripts/gitops-release-local.sh v2
set -euo pipefail
cd "$(dirname "$0")/.."
VERSION="${1:?usage: $0 <version, напр. v2>}"
CONFIG_DIR="${CONFIG_DIR:?вкажіть CONFIG_DIR - локальний клон GitOps-репо}"
TAG="${VERSION}-local$(date +%H%M)"

docker build -t "onnx-detector:${TAG}" app-detector/
kind load docker-image "onnx-detector:${TAG}" --name "${CLUSTER:-mlops}"

F="${CONFIG_DIR}/apps/detector/values.yaml"
# лише рядки з відступом 2 пробіли всередині image:/env: (див. apps/detector/values.yaml)
sed -i.bak -E \
  -e "s|^(  repository:)[^#]*|\1 onnx-detector     |" \
  -e "s|^(  tag:)[^#]*|\1 ${TAG}     |" \
  -e "s|^(  MODEL_VERSION:)[^#]*|\1 ${VERSION}     |" "$F"
rm -f "$F.bak"
git -C "$CONFIG_DIR" diff
git -C "$CONFIG_DIR" commit -am "detector: ${TAG} (local build)"
git -C "$CONFIG_DIR" push
echo "Готово. В ArgoCD натисніть Refresh або зачекайте до 30 с."
