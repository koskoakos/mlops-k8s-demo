# onnx-detector

Детекція об'єктів COCO (80 класів): SSD-MobileNet v1 з ONNX Model Zoo, onnxruntime на CPU, без GPU.
Модель приймає картинку будь-якого розміру як uint8 і вже повертає рамки після NMS, тож постобробки майже немає.

```bash
docker build -t onnx-detector:v1 .
docker run --rm -p 8000:8000 onnx-detector:v1
curl -s -F file=@photo.jpg localhost:8000/detect
curl -s -F file=@photo.jpg 'localhost:8000/detect?annotate=1' -o out.png
```

Змінні: `SCORE_THRESHOLD` (0.5), `MAX_SIDE` (640, більші фото зменшуються), `ORT_THREADS` (1).
Метрики Prometheus: `detect_requests_total`, `detected_objects_total{label}`, `detect_inference_seconds`.

Після першої збірки в логах буде sha256 моделі. Впиши його в `MODEL_SHA256` у Dockerfile,
щоб збірка падала, якщо файл моделі на сервері зміниться.
