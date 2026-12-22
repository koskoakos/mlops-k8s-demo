#!/usr/bin/env bash
# Робить із gitops/config-repo окремий Git-репо і пушить його в GitHub.
# Спершу створіть порожній ПРИВАТНИЙ репо на GitHub (без README), напр. mlops-gitops-config.
#   ./scripts/gitops-init-config-repo.sh git@github.com:<owner>/mlops-gitops-config.git ~/src/mlops-gitops-config
set -euo pipefail
cd "$(dirname "$0")/.."
REPO_URL="${1:?usage: $0 git@github.com:<owner>/<repo>.git <dir>}"
DIR="${2:?вкажіть каталог для клону, напр. ~/src/mlops-gitops-config}"

[ -e "$DIR" ] && { echo "$DIR вже існує"; exit 1; }
cp -r gitops/config-repo "$DIR"
# підставляємо адресу репо в усі Application
grep -rl 'git@github.com:YOUR_GH_USER/mlops-gitops-config.git' "$DIR" \
  | xargs sed -i.bak "s|git@github.com:YOUR_GH_USER/mlops-gitops-config.git|${REPO_URL}|g"
find "$DIR" -name '*.bak' -delete
cd "$DIR"
git init -b main
git add .
git commit -m "GitOps config: platform + detector + iris + mlflow"
git remote add origin "$REPO_URL"
git push -u origin main
echo "Готово: $DIR -> $REPO_URL"
