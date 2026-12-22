"""Сервіс детекції об'єктів: SSD-MobileNet v1 (ONNX Model Zoo) + onnxruntime на CPU.

Ендпоінти:
  POST /detect            - картинка (multipart, поле file) -> JSON з рамками
  POST /detect?annotate=1 - те саме, але повертає PNG з намальованими рамками
  GET  /detect/sample      - детекція на вбудованій картинці (для генератора трафіку в кластері)
  GET  /healthz, /readyz, /metrics, /

Для демо GitOps (тема 7):
  LATENCY_MS, LATENCY_JITTER_MS - штучна затримка кожного запиту до /detect*
  (затримка = LATENCY_MS + random(0..LATENCY_JITTER_MS)). Задається у values в Git.
"""
import asyncio
import io
import random
import os
import socket
import time
from contextlib import asynccontextmanager

import numpy as np
import onnxruntime as ort
from fastapi import FastAPI, File, HTTPException, Query, Response, UploadFile
from PIL import Image, ImageDraw
from prometheus_client import CONTENT_TYPE_LATEST, Counter, Gauge, Histogram, generate_latest

from coco_labels import COCO

MODEL_PATH = os.getenv("MODEL_PATH", "/app/model/ssd_mobilenet_v1.onnx")
MODEL_VERSION = os.getenv("MODEL_VERSION", "dev")
SCORE_THRESHOLD = float(os.getenv("SCORE_THRESHOLD", "0.5"))
MAX_SIDE = int(os.getenv("MAX_SIDE", "640"))          # великі фото зменшуємо, щоб не палити CPU
THREADS = int(os.getenv("ORT_THREADS", "1"))          # 1 потік на под: масштабуємось подами, а не потоками
LATENCY_MS = float(os.getenv("LATENCY_MS", "0"))      # «погана зміна» для демо: штучна затримка
LATENCY_JITTER_MS = float(os.getenv("LATENCY_JITTER_MS", "0"))

state: dict = {"session": None}

REQUESTS = Counter("detect_requests_total", "Detection requests", ["model_version"])
OBJECTS = Counter("detected_objects_total", "Detected objects", ["label"])
LATENCY = Histogram("detect_inference_seconds", "Inference latency",
                    buckets=(0.02, 0.05, 0.1, 0.2, 0.5, 1, 2, 5))
# Повна тривалість запиту (інференс + штучна затримка), з версією моделі - для Grafana і Argo Rollouts
REQUEST_LATENCY = Histogram("detector_request_duration_seconds", "Request duration incl. injected latency",
                            ["model_version", "endpoint"],
                            buckets=(0.025, 0.05, 0.075, 0.1, 0.15, 0.2, 0.3, 0.4, 0.5, 0.75, 1, 1.5, 2, 5))
# Завжди 1 на под: count by (model_version) показує, скільки подів кожної версії зараз живе
INFO = Gauge("detector_info", "Pod info", ["model_version", "latency_ms"])
INFO.labels(MODEL_VERSION, str(int(LATENCY_MS))).set(1)


async def injected_delay():
    if LATENCY_MS or LATENCY_JITTER_MS:
        await asyncio.sleep((LATENCY_MS + random.uniform(0, LATENCY_JITTER_MS)) / 1000)


def make_sample() -> Image.Image:
    """Синтетична картинка 320x240 для генератора трафіку (щоб не тягати фото в кластер)."""
    img = Image.new("RGB", (320, 240), (120, 160, 200))
    d = ImageDraw.Draw(img)
    d.rectangle((0, 170, 320, 240), fill=(90, 120, 60))
    d.rectangle((40, 110, 140, 175), fill=(180, 40, 40))
    d.ellipse((55, 160, 85, 190), fill=(20, 20, 20))
    d.ellipse((100, 160, 130, 190), fill=(20, 20, 20))
    d.ellipse((220, 40, 280, 100), fill=(250, 220, 90))
    return img


@asynccontextmanager
async def lifespan(app: FastAPI):
    opts = ort.SessionOptions()
    opts.intra_op_num_threads = THREADS
    opts.inter_op_num_threads = 1
    sess = ort.InferenceSession(MODEL_PATH, opts, providers=["CPUExecutionProvider"])
    state["session"] = sess
    state["input"] = sess.get_inputs()[0].name
    state["outputs"] = [o.name for o in sess.get_outputs()]
    state["sample"] = make_sample()
    yield


app = FastAPI(title="onnx-detector", lifespan=lifespan)


def run_detection(img: Image.Image) -> tuple[list[dict], Image.Image]:
    img = img.convert("RGB")
    img.thumbnail((MAX_SIDE, MAX_SIDE))
    w, h = img.size
    x = np.asarray(img, dtype=np.uint8)[None, ...]          # [1, H, W, 3], uint8
    with LATENCY.time():
        out = dict(zip(state["outputs"], state["session"].run(None, {state["input"]: x})))

    def get(prefix):
        return next(v for k, v in out.items() if k.startswith(prefix))

    n = int(get("num_detections")[0])
    boxes, scores, classes = get("detection_boxes")[0], get("detection_scores")[0], get("detection_classes")[0]
    dets = []
    for i in range(n):
        score = float(scores[i])
        if score < SCORE_THRESHOLD:
            continue
        ymin, xmin, ymax, xmax = boxes[i].tolist()               # нормовані [0, 1]
        label = COCO.get(int(classes[i]), f"class_{int(classes[i])}")
        OBJECTS.labels(label).inc()
        dets.append({
            "label": label,
            "score": round(score, 3),
            "box": [round(xmin * w), round(ymin * h), round(xmax * w), round(ymax * h)],  # x1,y1,x2,y2 у пікселях
        })
    return dets, img


@app.get("/healthz")
def healthz():
    return {"status": "ok"}


@app.get("/readyz")
def readyz():
    if state["session"] is None:
        raise HTTPException(503, "model not loaded")
    return {"status": "ready"}


@app.get("/")
def info():
    return {"model": "ssd_mobilenet_v1 (ONNX)", "model_version": MODEL_VERSION,
            "score_threshold": SCORE_THRESHOLD, "latency_ms": LATENCY_MS,
            "latency_jitter_ms": LATENCY_JITTER_MS, "pod": socket.gethostname()}


@app.get("/detect/sample")
async def detect_sample():
    if state["session"] is None:
        raise HTTPException(503, "model not loaded")
    REQUESTS.labels(MODEL_VERSION).inc()
    t0 = time.perf_counter()
    await injected_delay()
    dets, _ = run_detection(state["sample"].copy())
    elapsed = time.perf_counter() - t0
    REQUEST_LATENCY.labels(MODEL_VERSION, "sample").observe(elapsed)
    return {"count": len(dets), "duration_ms": round(elapsed * 1000, 1),
            "model_version": MODEL_VERSION, "pod": socket.gethostname()}


@app.post("/detect")
async def detect(file: UploadFile = File(...), annotate: bool = Query(False)):
    if state["session"] is None:
        raise HTTPException(503, "model not loaded")
    try:
        img = Image.open(io.BytesIO(await file.read()))
    except Exception:
        raise HTTPException(422, "not an image")
    REQUESTS.labels(MODEL_VERSION).inc()
    t0 = time.perf_counter()
    await injected_delay()
    dets, img = run_detection(img)
    elapsed = time.perf_counter() - t0
    REQUEST_LATENCY.labels(MODEL_VERSION, "detect").observe(elapsed)
    elapsed_ms = round(elapsed * 1000, 1)

    if annotate:
        draw = ImageDraw.Draw(img)
        for d in dets:
            draw.rectangle(d["box"], outline=(255, 0, 0), width=3)
            draw.text((d["box"][0] + 4, d["box"][1] + 2), f'{d["label"]} {d["score"]:.2f}', fill=(255, 0, 0))
        buf = io.BytesIO()
        img.save(buf, format="PNG")
        return Response(buf.getvalue(), media_type="image/png",
                        headers={"X-Pod": socket.gethostname(), "X-Inference-Ms": str(elapsed_ms)})

    return {"detections": dets, "count": len(dets), "inference_ms": elapsed_ms,
            "model_version": MODEL_VERSION, "pod": socket.gethostname()}


@app.get("/metrics")
def metrics():
    return Response(generate_latest(), media_type=CONTENT_TYPE_LATEST)
