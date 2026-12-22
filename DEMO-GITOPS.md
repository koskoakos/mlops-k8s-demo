# Шпаргалка демо: тема 7 (ArgoCD для Helm-деплою + GitOps)

Разом ~35 хв. `<- кажу` = що сказати, `👀` = що має бути на екрані.
Два репо: **код** (`mlops-k8s-demo`, цей) і **GitOps** (`mlops-gitops-config`, з папки `gitops/config-repo`).
Нижче `<you>` = ваш логін на GitHub, `$CFG` = локальний клон GitOps-репо.

Історія заняття: «Нова модель їде в прод без жодного `kubectl apply`. Погана зміна відкочується сама. Відкат = `git revert`».

---

## 0. Підготовка (вдома, один раз ~40 хв)

### 0.1 GitHub

1. Кодове репо (`mlops-k8s-demo`) має бути на GitHub, гілка `main`.
2. Створіть порожній **приватний** репо `mlops-gitops-config` (без README) і залийте туди конфіг:
   ```bash
   ./scripts/gitops-init-config-repo.sh git@github.com:<you>/mlops-gitops-config.git ~/src/mlops-gitops-config
   export CFG=~/src/mlops-gitops-config
   ```
3. Ключ для **ArgoCD** (лише читання GitOps-репо):
   ```bash
   ./scripts/gitops-repo-key.sh git@github.com:<you>/mlops-gitops-config.git
   ```
   Публічний ключ, який він надрукує -> `mlops-gitops-config` -> Settings -> Deploy keys -> Add, **без** write.
4. Ключ для **CI** (запис у GitOps-репо):
   ```bash
   ssh-keygen -t ed25519 -N "" -C detector-ci -f ~/.ssh/ci_config_key
   ```
   - `ci_config_key.pub` -> `mlops-gitops-config` -> Deploy keys -> Add, **з** "Allow write access".
   - `ci_config_key` (приватний) -> `mlops-k8s-demo` -> Settings -> Secrets and variables -> Actions -> Secret `CONFIG_REPO_DEPLOY_KEY`.
   - Там же, вкладка Variables: `CONFIG_REPO` = `<you>/mlops-gitops-config`.
5. Перший прогін CI: `mlops-k8s-demo` -> Actions -> detector-gitops -> Run workflow.
   - Після нього: GitHub -> ваш профіль -> Packages -> `onnx-detector` -> Package settings -> Change visibility -> **Public** (інакше kind не стягне образ без секрету).
   - Кластер ще не потрібен: CI лише закомітить у GitOps-репо `ghcr.io/<you>/onnx-detector:v1-<sha>`. Зробіть `git -C $CFG pull`.
   - Mac з Intel або Linux: у `.github/workflows/detector-gitops.yml` залиште `PLATFORMS: linux/amd64`, збірка буде вдвічі швидшою. Mac з Apple Silicon: потрібен arm64, лишайте обидві.

### 0.2 Кластер

Потрібно: Docker (у Docker Desktop >= 8 ГБ RAM, 4 CPU), kind, kubectl, terraform >= 1.5.
Бажано: плагін `kubectl argo rollouts` (`brew install argoproj/tap/kubectl-argo-rollouts`).

```bash
CONFIG_REPO_URL=git@github.com:<you>/mlops-gitops-config.git ./scripts/gitops-up.sh
```
Скрипт: kind -> збирає і вантажить `onnx-detector:v1`, `iris-api:v1` -> `terraform apply` у `gitops/terraform`
(ArgoCD, Secret repo-creds, root app) -> чекає, поки всі 6 Applications стануть Healthy (~10 хв).

```bash
./scripts/gitops-ports.sh          # окремий термінал, усі UI на localhost
./scripts/traffic.sh start         # 5 запитів/с у детектор зсередини кластера
pip install "mlflow==3.16.*" onnxruntime numpy
```

Зареєструйте базову версію в MLflow (тег візьміть з `$CFG/apps/detector/values.yaml`):
```bash
MLFLOW_TRACKING_URI=http://localhost:5001 python scripts/mlflow_register_detector.py \
  --version v1 --image ghcr.io/<you>/onnx-detector --tag v1-<sha> --prometheus http://localhost:9090 --alias production
```

### 0.3 Перед самим заняттям (за 15 хв)

- `kubectl -n argocd get applications`: усі **Synced / Healthy**.
- Трафік іде вже 10+ хв, щоб у Grafana була рівна лінія.
- Вкладки браузера: ArgoCD (8080), Grafana (3000, дашборд «Detector: GitOps canary»), Rollouts (3100, namespace detector),
  GitHub Actions кодового репо, Commits GitOps-репо, MLflow (5001).
- Термінали: **A** - команди (у корені кодового репо), **B** - `kubectl argo rollouts get rollout detector -n detector -w`.
- Збільште шрифт.

---

## 1. Гачок: «дивіться на цю лінію» (3 хв)

👀 Grafana: p95 ~50-100 мс, трафік 5 запитів/с, «Поди за версією»: `v1 (+0 ms)` = 4.

<- кажу: «Це прод-сервіс детекції. Зараз я викочу нову версію моделі, і жодного `kubectl apply` чи `helm upgrade` не буде. Дивіться на графік».

## 2. Push: CI збирає образ і комітить тег (5 хв, поки йде збірка)

```bash
echo v2 > app-detector/VERSION
git commit -am "detector: model v2" && git push
```
👀 GitHub Actions: job `build` (buildx -> GHCR -> smoke-тест), потім `bump-config`.

Поки збирається, відкрийте `.github/workflows/detector-gitops.yml`.
<- кажу: «CI не має доступу до кластера взагалі. Він лише кладе образ у реєстр і комітить один рядок у GitOps-репо. Це pull-модель: кластер сам тягне зміни».

👀 GitOps-репо -> Commits: коміт `detector: v2-<sha>` від `detector-ci[bot]`, diff на 3 рядки в `apps/detector/values.yaml`.

## 3. Sync: ArgoCD бачить коміт (2 хв)

👀 ArgoCD -> `detector`. Натисніть **Refresh** (ArgoCD сам опитує Git раз на 30 с; за замовчуванням раз на 3 хв, це `timeout.reconciliation` у `gitops/terraform/argocd-values.yaml`. Вебхук GitHub до kind на ноутбуці не дістанеться).

Auto-sync спрацює за секунди, тож OutOfSync видно лише мить. Diff показуємо так:
- **History and Rollback**: нова ревізія з повідомленням коміту;
- клік на ресурс `Rollout detector` -> **Diff** або **Live Manifest**: змінився тільки `image` і `MODEL_VERSION`.

<- кажу: «Git - джерело правди. ArgoCD порівнює Git і кластер і зводить різницю до нуля».

## 4. Canary 25% -> 50% -> 100% (3 хв)

👀 Термінал B або Rollouts UI: `Step 1/4 SetWeight 25`, потім pause 90s, `SetWeight 50`, pause 60s, done.
👀 Grafana:
- «Трафік за версією» (stacked): з'являється `v2`, частка ~25%, ~50%, 100%;
- «Поди за версією»: 3+1 -> 2+2 -> 0+4;
- «p95 за версією»: лінія v2 під червоним порогом 0.4 с;
- «Фаза rollout»: Progressing -> Healthy.

<- кажу: «Вага тут = частка подів, бо немає traffic router (Istio/NGINX). Паралельно йде аналіз: Argo Rollouts кожні 20 с питає Prometheus p95 лише нових подів».

## 5. Перемотка: як це зібрано (слайди 33-38, поки йде canary)

| Слайд | Показати |
|---|---|
| 33 | `gitops/terraform/main.tf`: `helm_release "argocd"` (той самий підхід, чарт 10.20.13 = ArgoCD v3.6) |
| 34-35 | там же `kubernetes_secret_v1 "repo_creds"` з міткою `argocd.argoproj.io/secret-type: repo-creds`. На слайді його робить VaultSecret, тут - deploy key з файлу. `kubectl -n argocd get secret -l argocd.argoproj.io/secret-type=repo-creds` |
| 36 | `kubectl -n argocd port-forward svc/argocd-server 8080:80` |
| 37 | `$CFG/argocd-apps/mlflow.yaml`: Helm-чарт ззовні + values з `apps/mlflow` (`sources` + `ref: values`), `automated: prune + selfHeal` |
| 38 | `kubectl get all -n mlflow` |

Далі покажіть, що ще вміє ArgoCD у тому ж репо:
- `argocd-apps/iris.yaml` -> `apps/iris/overlays/kind`: **Kustomize**, ArgoCD сам робить `kustomize build`;
- `argocd-apps/detector.yaml` -> `charts/ml-service`: **Helm** з локального чарту, values з `apps/detector`;
- `argocd-apps/` загалом: **app-of-apps**, `sync-wave` (-2 платформа, -1 дашборд, 0 застосунки).
- В UI ArgoCD -> `root`: дерево з усіма Applications.

## 6. Погана зміна: canary абортиться сам (3 хв)

GitHub -> GitOps-репо -> `apps/detector/values.yaml` -> ✏️ -> `LATENCY_MS: "800"` -> Commit to main.
(Або локально: `cd $CFG && sed -i 's/LATENCY_MS: "0"/LATENCY_MS: "800"/' apps/detector/values.yaml && git commit -am "detector: bad config" && git push`.)

ArgoCD -> Refresh.
👀 Grafana: нова лінія (той самий v2, інший хеш), p95 ~0.8-0.85 с, вище порогу. «Поди за версією»: `v2 (+800 ms)` = 1.
👀 Через ~1 хв: Rollouts -> AnalysisRun **Failed** -> rollout **Degraded**, canary-под зник, усі 4 поди знову стабільні. ArgoCD: `detector` **Synced / Degraded**.

<- кажу: «Ніхто нічого не натискав. Бачите, Git досі каже 800, тому ArgoCD чесно показує Degraded: кластер не відповідає бажаному стану, бо Rollouts відмовився його застосувати».

## 7. Відкат = git revert (1 хв)

```bash
cd $CFG && git pull && git revert --no-edit HEAD && git push
```
Refresh в ArgoCD.
👀 Rollout одразу **Healthy** без кроків canary (`rollbackWindow: revisions: 3` у чарті: повернення на недавню ревізію йде без аналізу). Grafana: лінія 800 мс зникла.

<- кажу: «Відкат - це звичайний коміт. Видно, хто, коли і чому. Жодних ручних `rollout undo` на проді».

## 8. Self-heal (2 хв)

```bash
kubectl -n iris scale deploy iris-api --replicas=0
kubectl -n iris get pods -w            # за кілька секунд знову 2 поди
kubectl -n detector delete svc detector  # ArgoCD створить його знову
```
👀 ArgoCD: `iris` на мить OutOfSync -> Synced.
<- кажу: «selfHeal: ручні зміни в кластері перезаписуються з Git. Тому в `apps/iris` немає HPA: ArgoCD і HPA сперечалися б за replicas (рішення - `ignoreDifferences`, закоментовано в `argocd-apps/iris.yaml`)».

## 9. MLflow: звідки взялась версія (3 хв)

```bash
MLFLOW_TRACKING_URI=http://localhost:5001 python scripts/mlflow_register_detector.py \
  --version v2 --image ghcr.io/<you>/onnx-detector --tag <тег з values.yaml> \
  --git-sha $(git rev-parse --short HEAD) --prometheus http://localhost:9090 --alias production
```
👀 MLflow -> Models -> `onnx-detector`: версії 1 і 2, alias `production` на 2, теги `image_tag` = рядок у `apps/detector/values.yaml`,
у run - метрика `prod_p95_latency_s` з живого Prometheus.

<- кажу: «Ланцюжок: версія в реєстрі -> образ -> коміт у GitOps -> под у кластері -> метрика назад у реєстр. Наступний крок у реальному проєкті: зміна alias `production` у MLflow запускає CI, який комітить тег. Людина лише апрувить PR».

Якщо треба: відкат v2 -> v1 = `git revert` коміту `detector: v2-...` від CI. Теж миттєво (rollbackWindow).

---

## Якщо щось пішло не так

| Симптом | Що робити |
|---|---|
| Application: `authentication required` / `repository not found` | `kubectl -n argocd get secret github-repo-creds -o yaml`: `url` має бути `git@github.com:<you>` (префікс), deploy key доданий у GitOps-репо |
| `detector`: `no matches for kind Rollout` | платформа ще ставиться; зачекайте `argo-rollouts` Healthy і натисніть Refresh |
| `ImagePullBackOff` на `ghcr.io/...` | пакет не Public. Або зробіть Public, або Secret `ghcr-pull` + `imagePullSecrets: [{name: ghcr-pull}]` у `apps/detector/values.yaml` |
| `exec format error` у поді | образ лише amd64, а kind на Apple Silicon: увімкніть `linux/arm64` у `PLATFORMS` |
| Grafana порожня | Prometheus -> http://localhost:9090/targets: має бути `podMonitor/detector/detector` UP; трафік: `kubectl -n traffic logs deploy/traffic` |
| AnalysisRun `Error` | `kubectl -n detector describe analysisrun`: адреса Prometheus у `charts/ml-service/values.yaml` (`rollout.analysis.prometheusAddress`) |
| canary пройшов, хоча 800 мс | мало трафіку на canary: `RPS=10 ./scripts/traffic.sh start`, або підніміть `LATENCY_MS` до `1500` |
| CI: `bump-config` не може запушити | deploy key `ci_config_key.pub` без "Allow write access", або `CONFIG_REPO` вказано неправильно |
| CI довго збирає (arm64 через QEMU) | план Б без CI: `CONFIG_DIR=$CFG ./scripts/gitops-release-local.sh v2` (локальна збірка + kind load + коміт тегу) |
| `kube-prometheus-stack` вічно OutOfSync | має бути `ServerSideApply=true` у `argocd-apps/platform-kube-prometheus-stack.yaml` (вже є); Sync -> Replace як крайній захід |

## Прибрати після заняття

```bash
./scripts/traffic.sh stop
kind delete cluster --name mlops      # terraform destroy не потрібен: стан лише в кластері
rm -f gitops/terraform/terraform.tfstate*
```
