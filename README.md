# Демо до заняття «Деплой ML-сервісів у Kubernetes (EKS)»

Один і той самий сервіс і ті самі маніфести працюють локально (kind) і в AWS (EKS).
Локально - для живого демо на занятті: безкоштовно і не залежить від AWS.
EKS - щоб показати «як у проді» або для ДЗ.

## Що всередині

| Шлях | Що це |
|---|---|
| `app/train.py` | тренує RandomForest на Iris, зберігає `model.joblib` + `metadata.json` |
| `app/main.py` | FastAPI: `/predict`, `/healthz`, `/readyz`, `/metrics` (Prometheus) |
| `app/Dockerfile` | multi-stage: модель тренується під час збірки і «запікається» в образ, запуск не від root |
| `k8s/base` | Namespace, ConfigMap, Deployment (probes, resources, rolling update), Service, HPA, PDB |
| `k8s/overlays/local` | образ для kind |
| `k8s/overlays/eks` | образ з ECR + internal NLB (відповідь на питання зі слайда 35 теми 5) |
| `kind/kind-config.yaml` | 1 control plane + 2 worker |
| `terraform/eks` | VPC + EKS (`terraform-aws-modules/eks/aws`) + ECR |
| `.github/workflows/deploy-eks.yml` | CI/CD: push → образ у ECR → rollout в EKS |

## Локально (kind)

Потрібно: Docker, [kind](https://kind.sigs.k8s.io/), kubectl.

```bash
make up                      # кластер + збірка + деплой v1
kubectl -n ml-serving port-forward svc/iris-api 8080:80
curl -s localhost:8080/predict -H 'Content-Type: application/json' \
  -d '{"instances":[[5.1,3.5,1.4,0.2]]}'
```

Сценарії для демо:

1. **Probes.** `MODEL_LOAD_DELAY_SECONDS=5` імітує важку модель: `kubectl -n ml-serving get pods -w` - под Running, але не Ready, поки модель вантажиться.
2. **Self-healing.** `kubectl -n ml-serving delete pod <pod>` - ReplicaSet піднімає новий.
3. **HPA.** Термінал 1: `kubectl -n ml-serving get hpa,pods -w`. Термінал 2: `make load`.
4. **Нова версія моделі.** `make v2` - rolling update без даунтайму, `rollout history`, `rollout undo`.
5. **Балансування.** Кілька запитів до `/predict` - у відповіді поле `pod` змінюється.

`make down` - видалити кластер.

## AWS EKS

Потрібно: AWS CLI з налаштованим профілем, Terraform >= 1.5, Docker, kubectl.

> Ресурси платні щогодини: control plane EKS, NAT Gateway, EC2-ноди. Піднімайте перед заняттям і робіть `make eks-destroy` одразу після.

```bash
make eks-init        # ~15-20 хв
make eks-deploy
kubectl -n ml-serving get svc iris-api   # internal NLB - доступний лише з VPC
```

Для перевірки зсередини VPC: `kubectl -n ml-serving run curl --rm -it --image=curlimages/curl -- curl -s http://iris-api/`.

## GitOps (тема 7: ArgoCD, Argo Rollouts, Grafana, CI)

Шпаргалка заняття: [`DEMO-GITOPS.md`](DEMO-GITOPS.md). Опис частин: [`gitops/README.md`](gitops/README.md).

| Шлях | Що це |
|---|---|
| `gitops/config-repo/` | вміст окремого GitOps-репо: app-of-apps, чарт з Rollout, values, дашборд Grafana |
| `gitops/terraform/` | bootstrap: ArgoCD + Secret repo-creds + root Application |
| `.github/workflows/detector-gitops.yml` | образ детектора -> GHCR -> smoke-тест -> коміт тегу в GitOps-репо |
| `scripts/gitops-up.sh` | kind + образи + terraform apply + очікування Healthy |
| `scripts/traffic.sh` | рівномірний трафік у детектор зсередини кластера |
| `scripts/mlflow_register_detector.py` | версія моделі в MLflow з тегом образу і p95 з Prometheus |

## Примітки

- Версія Kubernetes у `terraform/eks/variables.tf` - перевірте актуальну: `aws eks describe-cluster-versions`.
- Модуль EKS зафіксовано на `~> 20.0` (API з `cluster_name`/`cluster_version`); у v21 назви змінних інші.
- Доступ до кластера дається тому, хто робив `terraform apply` (`enable_cluster_creator_admin_permissions`), через EKS access entries замість ручного `aws-auth`.
