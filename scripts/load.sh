#!/usr/bin/env bash
# Навантаження на сервіс, щоб HPA додав поди. Запускати в кластері, без локальних утиліт.
# Дивитись у другому терміналі: kubectl -n ml-serving get hpa,pods -w
set -euo pipefail
kubectl -n ml-serving run load --rm -i --restart=Never --image=busybox:1.36 -- /bin/sh -c '
  i=0; while [ $i -lt 20 ]; do
    ( while true; do wget -q -O- --header="Content-Type: application/json" \
        --post-data="{\"instances\":[[5.1,3.5,1.4,0.2],[6.7,3.0,5.2,2.3]]}" \
        http://iris-api/predict >/dev/null; done ) &
    i=$((i+1)); done; sleep "${DURATION:-120}"'
