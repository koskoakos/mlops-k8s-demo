# --- stage 1: тренуємо модель під час збірки ---
FROM python:3.12-slim AS train
WORKDIR /build
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY train.py .
RUN python train.py /build/artifacts

# --- stage 2: легкий runtime-образ ---
FROM python:3.12-slim
WORKDIR /app
COPY requirements.txt .
RUN pip install --no-cache-dir -r requirements.txt
COPY main.py .
COPY --from=train /build/artifacts /app/artifacts
# не запускаємо від root
RUN useradd -u 10001 -m appuser
USER 10001
EXPOSE 8000
CMD ["uvicorn", "main:app", "--host", "0.0.0.0", "--port", "8000"]
