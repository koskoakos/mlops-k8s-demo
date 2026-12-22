#!/usr/bin/env bash
# Рівномірний легкий трафік на детектор зсередини кластера (а не через port-forward:
# port-forward тримає одне з'єднання з одним подом, і розподіл canary/stable не видно).
#   ./scripts/traffic.sh start      # RPS=5 за замовчуванням
#   RPS=10 ./scripts/traffic.sh start
#   ./scripts/traffic.sh stop
# Кожен запит - нове з'єднання, тож kube-proxy розкидає їх по подах пропорційно до кількості.
# Запити йдуть у фоні з таймаутом, тому темп не падає, навіть коли сервіс гальмує.
set -euo pipefail
RPS="${RPS:-5}"
URL="${URL:-http://detector.detector.svc/detect/sample}"
case "${1:-start}" in
  start)
    kubectl create namespace traffic --dry-run=client -o yaml | kubectl apply -f -
    kubectl -n traffic delete deploy traffic --ignore-not-found --wait=true >/dev/null
    kubectl -n traffic create deployment traffic --image=curlimages/curl:8.11.1 -- /bin/sh -c "
      delay=\$(awk 'BEGIN{print 1/${RPS}}')
      echo \"traffic: ${RPS} req/s -> ${URL}\"
      while true; do
        i=0
        while [ \$i -lt $((RPS * 10)) ]; do
          curl -s -o /dev/null --max-time 5 '${URL}' &
          sleep \$delay; i=\$((i+1))
        done
        wait
      done"
    kubectl -n traffic rollout status deploy/traffic --timeout=120s
    echo "Перевірка: kubectl -n traffic logs deploy/traffic | head -1"
    ;;
  stop)
    kubectl delete namespace traffic --ignore-not-found
    ;;
  *) echo "usage: $0 start|stop"; exit 1 ;;
esac
