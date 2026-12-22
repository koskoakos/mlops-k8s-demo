# --- stage 1: завантажуємо модель під час збірки ---
FROM python:3.12-slim AS model
ARG MODEL_URL=https://huggingface.co/onnxmodelzoo/ssd_mobilenet_v1_12/resolve/main/ssd_mobilenet_v1_12.onnx
# Порожньо = без перевірки. Після першої збірки впиши sha256 сюди, щоб образ був відтворюваний.
ARG MODEL_SHA256=""
ADD ${MODEL_URL} /model/ssd_mobilenet_v1.onnx
# ADD з URL ставить права 600, а сервіс працює не від root
RUN chmod 644 /model/ssd_mobilenet_v1.onnx \
 && if [ -n "$MODEL_SHA256" ]; then echo "$MODEL_SHA256  /model/ssd_mobilenet_v1.onnx" | sha256sum -c -; fi \
 && sha256sum /model/ssd_mobilenet_v1.onnx

# --- stage 2: runtime ---
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY coco_labels.py main.py ./
COPY --from=model /model /app/model
RUN useradd -u 10001 -m appuser
USER 10001
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
