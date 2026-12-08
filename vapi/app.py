import os
import logging
import time
from flask import Flask, jsonify, request
from prometheus_client import Counter, Histogram, generate_latest, CONTENT_TYPE_LATEST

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

# ── Metrics ───────────────────────────────────────────────────────────────
REQUEST_COUNT = Counter("vapi_requests_total", "Total requests", ["method", "endpoint", "status"])
REQUEST_LATENCY = Histogram("vapi_request_duration_seconds", "Latency", ["method", "endpoint"])


@app.before_request
def start_timer():
    request.start_time = time.time()


@app.after_request
def record_metrics(response):
    if hasattr(request, "start_time"):
        duration = time.time() - request.start_time
        REQUEST_COUNT.labels(method=request.method, endpoint=request.path, status=response.status_code).inc()
        REQUEST_LATENCY.labels(method=request.method, endpoint=request.path).observe(duration)
    return response


# ── Routes ────────────────────────────────────────────────────────────────────


@app.route("/")
def index():
    return jsonify({
        "service": "vapi-handler",
        "version": APP_VERSION,
        "env": APP_ENV,
        "status": "active"
    })


@app.route("/health")
def health():
    return jsonify({"status": "healthy"}), 200


@app.route("/ready")
def ready():
    return jsonify({"status": "ready"}), 200


@app.route("/webhook", methods=["POST"])
def vapi_webhook():
    """Handle Vapi webhooks."""
    data = request.json
    logger.info(f"Received Vapi webhook: {data}")
    # Process Vapi event (e.g. call.started, assistant.request, etc.)
    return jsonify({"status": "received", "data": data}), 200


@app.route("/metrics")
def metrics():
    return generate_latest(), 200, {"Content-Type": CONTENT_TYPE_LATEST}


if __name__ == "__main__":
    port = int(os.getenv("PORT", 8080))
    app.run(host="0.0.0.0", port=port)
