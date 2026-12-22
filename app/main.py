"""Inference-сервіс: FastAPI + модель з образу.
Ендпоінти під Kubernetes:
  /healthz  - liveness probe (процес живий)
  /readyz   - readiness probe (модель завантажена, можна слати трафік)
  /predict  - інференс
  /metrics  - метрики Prometheus
"""
import json
import os
import socket
import time
from contextlib import asynccontextmanager
from pathlib import Path

import joblib
import numpy as np
from fastapi import FastAPI, HTTPException, Response
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Histogram, generate_latest
from pydantic import BaseModel, Field

MODEL_DIR = Path(os.getenv("MODEL_DIR", "/app/artifacts"))
MODEL_VERSION = os.getenv("MODEL_VERSION", "dev")
# Імітація «важкої» моделі: скільки секунд вантажиться (видно, як readiness тримає трафік)
LOAD_DELAY = float(os.getenv("MODEL_LOAD_DELAY_SECONDS", "0"))

state = {"model": None, "meta": {}}

PREDICTIONS = Counter("predictions_total", "Number of predictions", ["model_version", "label"])
LATENCY = Histogram("predict_latency_seconds", "Prediction latency")


@asynccontextmanager
async def lifespan(app: FastAPI):
    time.sleep(LOAD_DELAY)
    state["model"] = joblib.load(MODEL_DIR / "model.joblib")
    state["meta"] = json.loads((MODEL_DIR / "metadata.json").read_text())
    yield


app = FastAPI(title="iris-inference", lifespan=lifespan)


class Features(BaseModel):
    instances: list[list[float]] = Field(..., examples=[[[5.1, 3.5, 1.4, 0.2]]])


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


@app.get("/readyz")
def readyz():
    if state["model"] is None:
        raise HTTPException(503, "model not loaded")
    return {"status": "ready"}


@app.get("/")
def info():
    return {"model_version": MODEL_VERSION, "pod": socket.gethostname(), **state["meta"]}


@app.post("/predict")
def predict(body: Features):
    if state["model"] is None:
        raise HTTPException(503, "model not loaded")
    with LATENCY.time():
        X = np.asarray(body.instances, dtype=float)
        if X.ndim != 2 or X.shape[1] != 4:
            raise HTTPException(422, "expected shape [n, 4]")
        preds = state["model"].predict(X)
    names = state["meta"]["classes"]
    labels = [names[int(p)] for p in preds]
    for label in labels:
        PREDICTIONS.labels(MODEL_VERSION, label).inc()
    return {"predictions": labels, "model_version": MODEL_VERSION, "pod": socket.gethostname()}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
