#!/usr/bin/env bash
# Усі UI демо одним рухом (у фоні). Ctrl+C - закрити всі.
#   ./scripts/gitops-ports.sh
set -uo pipefail
pf() { while true; do kubectl -n "$1" port-forward "svc/$2" "$3" >/dev/null 2>&1; sleep 1; done & }
pf argocd        argocd-server                    8080:80
pf monitoring    kube-prometheus-stack-grafana    3000:80
pf monitoring    kube-prometheus-stack-prometheus 9090:9090
pf argo-rollouts argo-rollouts-dashboard          3100:3100
pf mlflow        mlflow                           5001:80
echo "ArgoCD     http://localhost:8080  (admin / $(kubectl -n argocd get secret argocd-initial-admin-secret -o jsonpath='{.data.password}' 2>/dev/null | base64 -d))"
echo "Grafana    http://localhost:3000  (admin / admin) -> дашборд «Detector: GitOps canary»"
echo "Rollouts   http://localhost:3100/rollouts  (вгорі оберіть namespace detector)"
echo "Prometheus http://localhost:9090/targets"
echo "MLflow     http://localhost:5001"
trap 'kill $(jobs -p) 2>/dev/null; exit 0' INT TERM
wait
