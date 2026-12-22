# Helm-частина демо (тема 6)

`ml-service` - один чарт для будь-якої моделі за HTTP. Модель задається файлом values.

| Файл | Для чого |
|---|---|
| `ml-service/` | сам чарт: Deployment, Service, ConfigMap, HPA, PDB |
| `values-iris.yaml` | iris-api |
| `values-mobilenet.yaml` | mobilenet: більші ресурси, довший старт. Підправ образ, порт і шляхи probes під свій сервіс |
| `values-detector.yaml` | детекція об'єктів на ONNX (SSD-MobileNet v1), сервіс у `app-detector/` |
| `values-eks.yaml` | додається поверх моделі в EKS: internal NLB |
| `values-mlflow.yaml` | MLflow з community-charts (Bitnami з серпня 2025 без безкоштовних оновлених образів) |

## Сценарій на занятті

```bash
cd helm

# 1. Що всередині і що Helm згенерує
helm lint ./ml-service -f values-iris.yaml
helm template iris ./ml-service -f values-iris.yaml | less

# 2. Деплой двох моделей одним чартом
helm install iris      ./ml-service -n ml-helm --create-namespace -f values-iris.yaml
helm install mobilenet ./ml-service -n ml-helm -f values-mobilenet.yaml
helm install detector  ./ml-service -n ml-helm -f values-detector.yaml
helm list -n ml-helm
kubectl -n ml-helm get pods,svc,hpa

# Детекція: картинка з рамками
kubectl -n ml-helm port-forward svc/detector-ml-service 8081:80 &
curl -s -F file=@photo.jpg localhost:8081/detect | jq
curl -s -F file=@photo.jpg 'localhost:8081/detect?annotate=1' -o out.png && open out.png

# 3. Оновлення версії моделі, історія, відкат
helm upgrade iris ./ml-service -n ml-helm -f values-iris.yaml --set image.tag=v2 --set env.MODEL_VERSION=v2
helm history iris -n ml-helm
helm rollback iris 1 -n ml-helm

# 4. Зміна лише конфігу теж перезапускає поди (анотація checksum/config)
helm upgrade iris ./ml-service -n ml-helm -f values-iris.yaml --set env.MODEL_LOAD_DELAY_SECONDS=10

# 5. MLflow
helm repo add community-charts https://community-charts.github.io/helm-charts
helm install mlflow community-charts/mlflow -n mlflow --create-namespace -f values-mlflow.yaml
kubectl -n mlflow port-forward svc/mlflow 5001:80
# у браузері http://localhost:5001

# Прибрати
helm uninstall iris mobilenet detector -n ml-helm
helm uninstall mlflow -n mlflow
```

Для kind образи моделей треба попередньо завантажити в кластер:
`kind load docker-image iris-api:v1 mobilenet-api:v1 onnx-detector:v1 --name mlops`.

Образ детектора: `docker build -t onnx-detector:v1 app-detector/` (модель ~28 МБ завантажується під час збірки з ONNX Model Zoo на Hugging Face).

Helm-релізи живуть в окремому namespace `ml-helm`, тому не конфліктують з Kustomize-версією з `make up` у `ml-serving`.
