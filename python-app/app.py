"""
Production-ready Flask application with:
- Health checks (/health, /ready)
- Prometheus metrics (/metrics)
- Structured JSON logging
- Graceful shutdown
"""

import os
import logging
import signal
import sys
import time
from flask import Flask, jsonify, request
from prometheus_client import (
    Counter, Histogram, Gauge,
    generate_latest, CONTENT_TYPE_LATEST,
    CollectorRegistry, multiprocess
)

# ── Logging ───────────────────────────────────────────────────────────────────
logging.basicConfig(
    level=logging.INFO,
    format='{"time":"%(asctime)s","level":"%(levelname)s","msg":"%(message)s"}'
)
logger = logging.getLogger(__name__)

# ── App ───────────────────────────────────────────────────────────────────────
app = Flask(__name__)
APP_VERSION = os.getenv("APP_VERSION", "1.0.0")
APP_ENV = os.getenv("APP_ENV", "production")

# ── Prometheus Metrics ────────────────────────────────────────────────────────
REQUEST_COUNT = Counter(
    "http_requests_total",
    "Total HTTP requests",
    ["method", "endpoint", "status_code"]
)

REQUEST_LATENCY = Histogram(
    "http_request_duration_seconds",
    "HTTP request latency",
    ["method", "endpoint"],
    buckets=[0.01, 0.05, 0.1, 0.25, 0.5, 1.0, 2.5, 5.0]
)

ACTIVE_REQUESTS = Gauge(
    "http_active_requests",
    "Number of active HTTP requests"
)

APP_INFO = Gauge(
    "app_info",
    "Application metadata",
    ["version", "env"]
)
APP_INFO.labels(version=APP_VERSION, env=APP_ENV).set(1)


# ── Middleware ─────────────────────────────────────────────────────────────────

@app.before_request
def before_request():
    request.start_time = time.time()
    ACTIVE_REQUESTS.inc()


@app.after_request
def after_request(response):
    duration = time.time() - request.start_time
    ACTIVE_REQUESTS.dec()
    REQUEST_COUNT.labels(
        method=request.method,
        endpoint=request.path,
        status_code=response.status_code
    ).inc()
    REQUEST_LATENCY.labels(
        method=request.method,
        endpoint=request.path
    ).observe(duration)
    logger.info(
        f"method={request.method} path={request.path} "
        f"status={response.status_code} duration={duration:.4f}s"
    )
    return response


# ── Routes ────────────────────────────────────────────────────────────────────


@app.route("/")
def index():
    return jsonify({
        "service": "python-app",
        "version": APP_VERSION,
        "env": APP_ENV,
        "status": "running"
    })


@app.route("/health")
def health():
    """Liveness probe — always returns 200 if the process is alive."""
    return jsonify({"status": "healthy"}), 200


@app.route("/ready")
def ready():
    """Readiness probe — add real dependency checks here."""
    checks = {
        "app": "ok"
        # "db": check_db_connection(),
    }
    return jsonify({"status": "ready", "checks": checks}), 200


@app.route("/api/v1/items", methods=["GET"])
def get_items():
    items = [
        {"id": 1, "name": "Item One", "price": 9.99},
        {"id": 2, "name": "Item Two", "price": 19.99},
        {"id": 3, "name": "Item Three", "price": 29.99},
    ]
    return jsonify({"items": items, "count": len(items)}), 200


@app.route("/api/v1/items/<int:item_id>", methods=["GET"])
def get_item(item_id):
    items = {1: "Item One", 2: "Item Two", 3: "Item Three"}
    if item_id not in items:
        return jsonify({"error": "Not found"}), 404
    return jsonify({"id": item_id, "name": items[item_id]}), 200


@app.route("/metrics")
def metrics():
    """Prometheus metrics endpoint."""
    registry = CollectorRegistry()
    multiprocess.MultiProcessCollector(registry)
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


# ── Graceful Shutdown ──────────────────────────────────────────────────────────


_shutdown = False


def handle_shutdown(signum, frame):
    global _shutdown
    logger.info(f"Received signal {signum}. Starting graceful shutdown...")
    _shutdown = True
    sys.exit(0)


signal.signal(signal.SIGTERM, handle_shutdown)
signal.signal(signal.SIGINT, handle_shutdown)

# ── Entry Point ────────────────────────────────────────────────────────────────
if __name__ == "__main__":
    port = int(os.getenv("PORT", 5000))
    debug = os.getenv("FLASK_DEBUG", "false").lower() == "true"
    logger.info(f"Starting python-app v{APP_VERSION} on port {port}")
    app.run(host="0.0.0.0", port=port, debug=debug)
