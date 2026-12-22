# GitOps-частина демо (тема 7: ArgoCD для Helm-деплою)

| Шлях | Що це |
|---|---|
| `config-repo/` | вміст окремого GitOps-репо: ArgoCD Applications (app-of-apps), чарт, values, дашборд |
| `terraform/` | bootstrap: ArgoCD (Helm, як на слайді 33), Secret repo-creds (слайди 34-35), root Application |
| `../.github/workflows/detector-gitops.yml` | CI: образ детектора -> GHCR -> smoke-тест -> коміт тегу в GitOps-репо |
| `../scripts/gitops-*.sh`, `traffic.sh` | підготовка, запасний реліз без CI, генератор трафіку |
| `../scripts/mlflow_register_detector.py` | версія моделі в MLflow Registry з тегом образу і p95 з Prometheus |
| `../DEMO-GITOPS.md` | шпаргалка заняття |

## Чому Terraform ставить лише ArgoCD

Terraform розв'язує курку-і-яйце: щоб ArgoCD щось розгорнув з Git, сам ArgoCD має з'явитися не з Git.
Усе інше - Prometheus/Grafana, Argo Rollouts, дашборд, застосунки - ArgoCD тягне з GitOps-репо.
Плюси для заняття: в UI ArgoCD видно все дерево (платформа + застосунки), а зміна версії
Prometheus - це такий самий PR, як зміна тегу моделі. Порядок задають sync-wave:
платформа (-2) -> дашборд (-1) -> застосунки (0). Щоб хвилі чекали Healthy, в `argocd-values.yaml`
додано health-перевірку для `Application` (за замовчуванням ArgoCD її не робить).

## Що змінилось у кодовому репо

- `app-detector/main.py`: `LATENCY_MS` + `LATENCY_JITTER_MS` (штучна затримка), гістограма
  `detector_request_duration_seconds{model_version}`, `detector_info`, `GET /detect/sample` для трафіку.
- `app-detector/VERSION`: версія моделі, з якої CI робить тег `<VERSION>-<sha7>`.

Чарт `helm/ml-service` теми 6 не чіпали. Версія з Rollouts лежить у `config-repo/charts/ml-service` (0.2.0).
