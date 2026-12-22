"""Тренує iris кілька разів з різними гіперпараметрами і логує все в MLflow.
Запуск: MLFLOW_TRACKING_URI=http://localhost:5001 python scripts/mlflow_log.py
Потрібно локально: pip install mlflow scikit-learn
"""
import mlflow
from sklearn.datasets import load_iris
from sklearn.ensemble import RandomForestClassifier
from sklearn.metrics import accuracy_score, f1_score
from sklearn.model_selection import train_test_split

X, y = load_iris(return_X_y=True)
X_tr, X_te, y_tr, y_te = train_test_split(X, y, test_size=0.3, random_state=0, stratify=y)

mlflow.set_experiment("iris-k8s-demo")
for n_estimators, max_depth in [(10, 2), (50, 3), (100, None)]:
    with mlflow.start_run(run_name=f"rf-{n_estimators}-{max_depth}"):
        model = RandomForestClassifier(n_estimators=n_estimators, max_depth=max_depth, random_state=0)
        model.fit(X_tr, y_tr)
        pred = model.predict(X_te)
        mlflow.log_params({"n_estimators": n_estimators, "max_depth": max_depth})
        mlflow.log_metrics({"accuracy": accuracy_score(y_te, pred),
                            "f1_macro": f1_score(y_te, pred, average="macro")})
        mlflow.set_tag("source", "k8s-lecture")
        print(f"logged rf-{n_estimators}-{max_depth}: acc={accuracy_score(y_te, pred):.3f}")
