# Шпаргалка демо: тема 6 (деплой ML-сервісів у Kubernetes)

Всі команди виконуються з кореня репо. Разом ~30 хв. `<- кажу` = що сказати, `👀` = що має бути на екрані.

---

## 0. До заняття (вдома або за 20 хв)

```bash
make up                                   # kind + iris-api через Kustomize + metrics-server
docker build -t iris-api:v2 app/
docker build -t onnx-detector:v1 app-detector/
kind load docker-image iris-api:v2 onnx-detector:v1 --name mlops
helm repo add community-charts https://community-charts.github.io/helm-charts && helm repo update
pip install mlflow scikit-learn           # для кроку 5
kubectl get pods -A                       # усе Running
```

- Поклади поруч `photo.jpg` з людьми, машинами або котом.
- Відкрий 3 вкладки терміналу: **A** - команди, **B** - `watch`, **C** - port-forward.
- Збільш шрифт терміналу.

---

## 1. kubectl - ручний підхід (5 хв)

```bash
kubectl -n ml-serving get deploy,rs,pods,svc,hpa
kubectl -n ml-serving get deploy iris-api -o yaml | less      # q - вихід
kubectl -n ml-serving describe pod -l app=iris-api | tail -20
```
<- кажу: «Ось що насправді лежить у кластері: Deployment -> ReplicaSet -> Pod. Усі інші підходи генерують саме ці YAML».

**C:** `kubectl -n ml-serving port-forward svc/iris-api 8080:80`
```bash
curl -s localhost:8080/predict -H 'Content-Type: application/json' \
  -d '{"instances":[[5.1,3.5,1.4,0.2]]}'
```
👀 `"predictions":["setosa"]` і поле `pod`.

**B:** `kubectl -n ml-serving get pods -w`
```bash
kubectl -n ml-serving delete pod -l app=iris-api --wait=false
```
👀 нові поди: спершу `0/1`, потім `1/1` (readiness чекає на модель ~5 с). <- кажу: «Self-healing і readiness».

---

## 2. Kustomize - одна база, різні середовища (5 хв)

```bash
find k8s -type f | sort
kubectl kustomize k8s/overlays/local | grep -A3 "kind: Service"
kubectl kustomize k8s/overlays/eks   | grep -A8 "kind: Service"
```
👀 у eks: `type: LoadBalancer` + анотації internal NLB.
<- кажу: «База одна, overlay патчить лише різницю. Це і є відповідь на питання про сервіс тільки для VPC».

---

## 3. Helm - власний чарт (10 хв)

```bash
helm create /tmp/demo-chart && find /tmp/demo-chart -type f | sort    # показати, що генерує helm create
cd helm
find ml-service -type f | sort
cat values-iris.yaml
helm lint ./ml-service -f values-iris.yaml
helm template iris ./ml-service -f values-iris.yaml | less
```
<- кажу: «values.yaml + шаблони = звичайні маніфести. `template` показує їх до деплою».

```bash
helm install iris ./ml-service -n ml-helm --create-namespace -f values-iris.yaml
helm list -n ml-helm
```
**B:** `kubectl -n ml-helm get pods -w`

**C** (Ctrl+C попередній): `kubectl -n ml-helm port-forward svc/iris-ml-service 8080:80`
```bash
curl -s localhost:8080/
```
👀 `"model_version":"v1"`.

Оновлення моделі і відкат:
```bash
helm upgrade iris ./ml-service -n ml-helm -f values-iris.yaml \
  --set image.tag=v2 --set env.MODEL_VERSION=v2
helm history iris -n ml-helm
```
👀 у **B** rolling update: нові поди піднімаються, старі зникають, без даунтайму.
Перезапусти port-forward у **C**, потім `curl -s localhost:8080/` і побачиш `"model_version":"v2"`.
```bash
helm rollback iris 1 -n ml-helm
helm history iris -n ml-helm
```
<- кажу: «Кожен upgrade - ревізія. Rollback - одна команда».

---

## 4. Той самий чарт - інша модель: детекція + HPA (5 хв)

```bash
helm install detector ./ml-service -n ml-helm -f values-detector.yaml
kubectl -n ml-helm rollout status deploy/detector-ml-service
```
**C:** `kubectl -n ml-helm port-forward svc/detector-ml-service 8081:80`
```bash
curl -s -F file=@../photo.jpg localhost:8081/detect | python3 -m json.tool
curl -s -F file=@../photo.jpg 'localhost:8081/detect?annotate=1' -o /tmp/out.png && open /tmp/out.png
```
👀 фото з рамками. <- кажу: «Чарт той самий, змінився лише values-файл».

HPA під навантаженням:

**B:** `kubectl -n ml-helm get hpa,pods -w`
```bash
for i in $(seq 1 400); do curl -s -o /dev/null -F file=@../photo.jpg localhost:8081/detect & \
  [ $((i % 20)) -eq 0 ] && wait; done
```
👀 за ~1 хв TARGETS росте понад 60%, REPLICAS 1 -> 2-4.
<- кажу: «port-forward б'є в один под, але HPA бачить CPU і додає репліки. Через Service навантаження розподілилось би».

---

## 5. MLflow через Helm (5 хв)

```bash
helm install mlflow community-charts/mlflow -n mlflow --create-namespace -f values-mlflow.yaml
kubectl -n mlflow get pods -w                # чекаємо 1/1 Running, потім Ctrl+C
```
**C:** `kubectl -n mlflow port-forward svc/mlflow 5001:80`, у браузері http://localhost:5001
```bash
cd ..
MLFLOW_TRACKING_URI=http://localhost:5001 python scripts/mlflow_log.py
```
👀 в UI експеримент `iris-k8s-demo` з 3 runs. Відміть їх і натисни Compare.
<- кажу: «Tracking-сервер теж просто Helm-реліз. Наступного разу ArgoCD робитиме ці install/upgrade сам з Git».

---

## Якщо щось пішло не так

| Бачу | Роблю |
|---|---|
| `ErrImagePull` / `ImagePullBackOff` | `kind load docker-image <образ> --name mlops`, потім `kubectl -n <ns> delete pod <под>` |
| `Pending` | `kubectl -n <ns> describe pod <под>` -> якщо `Insufficient cpu`: `helm upgrade ... --set resources.requests.cpu=100m` |
| HPA `TARGETS <unknown>` | metrics-server ще стартує, почекай ~1 хв |
| port-forward відпав після upgrade | просто запусти його знову |
| MLflow не стартує | `kubectl -n mlflow logs deploy/mlflow --tail=30`; якщо не лагодиться за хвилину, `helm uninstall mlflow -n mlflow` і показати скріни, які зробив вдома |
| `helm install`: `cannot re-use a name` | `helm uninstall <реліз> -n <ns>` або `helm upgrade --install` |

## Прибрати після заняття

```bash
helm uninstall iris detector -n ml-helm
helm uninstall mlflow -n mlflow
make down
```
