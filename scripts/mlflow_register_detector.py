"""Реєструє версію детектора в MLflow Model Registry і пов'язує її з образом, який задеплоїв ArgoCD.

Ідея для заняття: тег образу в GitOps-репо (apps/detector/values.yaml) - це не випадковий рядок,
а конкретна версія моделі в реєстрі. У MLflow видно: версія N -> образ :тег -> git-коміт -> p95 з проду.

  kubectl -n mlflow port-forward svc/mlflow 5001:80
  kubectl -n monitoring port-forward svc/kube-prometheus-stack-prometheus 9090:9090   # опційно
  MLFLOW_TRACKING_URI=http://localhost:5001 python scripts/mlflow_register_detector.py \
      --version v2 --image ghcr.io/<owner>/onnx-detector --tag v2-abc1234 \
      --prometheus http://localhost:9090 --onnx ./ssd_mobilenet_v1.onnx --alias production

Потрібно локально: pip install "mlflow==3.16.*" (як на сервері); для --onnx ще onnxruntime numpy.
"""
import argparse
import json
import time
import urllib.parse
import urllib.request

import mlflow
from mlflow import MlflowClient

MODEL_NAME = "onnx-detector"


class OnnxDetector(mlflow.pyfunc.PythonModel):
    """Обгортка, щоб модель можна було зареєструвати і завантажити через mlflow.pyfunc."""

    def load_context(self, context):
        import onnxruntime as ort
        self.sess = ort.InferenceSession(context.artifacts["onnx"], providers=["CPUExecutionProvider"])

    def predict(self, context, model_input, params=None):
        return self.sess.run(None, {self.sess.get_inputs()[0].name: model_input})


def prom_p95(base_url: str, version: str) -> float | None:
    """p95 цієї версії з живого кластера за останні 5 хв (метрика з app-detector/main.py)."""
    q = ('histogram_quantile(0.95, sum by (le) (rate('
         f'detector_request_duration_seconds_bucket{{model_version="{version}"}}[5m])))')
    url = f"{base_url.rstrip('/')}/api/v1/query?{urllib.parse.urlencode({'query': q})}"
    with urllib.request.urlopen(url, timeout=5) as r:
        res = json.load(r)["data"]["result"]
    if not res or res[0]["value"][1] in ("NaN", "+Inf"):
        return None
    return float(res[0]["value"][1])


def bench_onnx(path: str, n: int = 30) -> dict:
    """Локальний бенчмарк інференсу (без мережі і штучної затримки)."""
    import numpy as np
    import onnxruntime as ort
    sess = ort.InferenceSession(path, providers=["CPUExecutionProvider"])
    x = np.random.randint(0, 255, (1, 480, 640, 3), dtype=np.uint8)
    name = sess.get_inputs()[0].name
    sess.run(None, {name: x})                     # прогрів
    ts = []
    for _ in range(n):
        t0 = time.perf_counter()
        sess.run(None, {name: x})
        ts.append(time.perf_counter() - t0)
    ts.sort()
    return {"bench_p50_s": ts[len(ts) // 2], "bench_p95_s": ts[int(len(ts) * 0.95) - 1]}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--version", required=True, help="MODEL_VERSION, напр. v2")
    ap.add_argument("--image", required=True, help="ghcr.io/<owner>/onnx-detector")
    ap.add_argument("--tag", required=True, help="тег образу з apps/detector/values.yaml")
    ap.add_argument("--git-sha", default="", help="коміт кодового репо")
    ap.add_argument("--onnx", help="шлях до .onnx: модель потрапить у реєстр + локальний бенчмарк")
    ap.add_argument("--prometheus", help="URL Prometheus: залогувати p95 цієї версії з кластера")
    ap.add_argument("--alias", help="напр. production: alias на цю версію в реєстрі")
    a = ap.parse_args()

    mlflow.set_experiment(MODEL_NAME)
    with mlflow.start_run(run_name=f"{a.version} ({a.tag})") as run:
        mlflow.log_params({"model_version": a.version, "image": f"{a.image}:{a.tag}",
                           "git_sha": a.git_sha or "n/a", "arch": "ssd_mobilenet_v1", "runtime": "onnxruntime-cpu"})
        if a.onnx:
            mlflow.log_metrics(bench_onnx(a.onnx))
        if a.prometheus:
            p95 = prom_p95(a.prometheus, a.version)
            if p95 is not None:
                mlflow.log_metric("prod_p95_latency_s", p95)
                print(f"p95 з кластера для {a.version}: {p95 * 1000:.0f} ms")
            else:
                print(f"У Prometheus ще немає даних для model_version={a.version}")
        info = mlflow.pyfunc.log_model(
            name="model",
            python_model=OnnxDetector(),
            artifacts={"onnx": a.onnx} if a.onnx else None,
            pip_requirements=["onnxruntime", "numpy"],
            registered_model_name=MODEL_NAME,
        )

    client = MlflowClient()
    mv = info.registered_model_version
    for k, v in {"image": a.image, "image_tag": a.tag, "model_version": a.version,
                 "gitops_file": "apps/detector/values.yaml"}.items():
        client.set_model_version_tag(MODEL_NAME, str(mv), k, v)
    client.update_model_version(MODEL_NAME, str(mv),
                                description=f"Задеплоєно через ArgoCD як {a.image}:{a.tag}")
    if a.alias:
        client.set_registered_model_alias(MODEL_NAME, a.alias, str(mv))
    print(f"{MODEL_NAME} версія {mv} -> {a.image}:{a.tag} (run {run.info.run_id})"
          + (f", alias '{a.alias}'" if a.alias else ""))


if __name__ == "__main__":
    main()
