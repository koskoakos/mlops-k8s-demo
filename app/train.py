"""Тренує просту модель (Iris, RandomForest) і зберігає артефакт model.joblib.
Запускається під час docker build, тож модель «запікається» в образ:
версія образу = версія моделі."""
import json
import sys
from pathlib import Path

import joblib
from sklearn.datasets import load_iris
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score
from sklearn.model_selection import train_test_split

out = Path(sys.argv[1] if len(sys.argv) > 1 else "artifacts")
out.mkdir(parents=True, exist_ok=True)

X, y = load_iris(return_X_y=True)
X_tr, X_te, y_tr, y_te = train_test_split(X, y, test_size=0.2, random_state=42, stratify=y)
model = RandomForestClassifier(n_estimators=100, random_state=42).fit(X_tr, y_tr)
acc = accuracy_score(y_te, model.predict(X_te))

joblib.dump(model, out / "model.joblib")
(out / "metadata.json").write_text(json.dumps({
    "model": "RandomForestClassifier",
    "dataset": "iris",
    "accuracy": round(acc, 4),
    "classes": load_iris().target_names.tolist(),
}, indent=2))
print(f"saved model to {out}, test accuracy={acc:.3f}")
