"""Tests for the Python Flask application."""

import os
import pytest

# Set multiprocess dir before importing app
os.environ["PROMETHEUS_MULTIPROC_DIR"] = "/tmp/test_prometheus"
os.makedirs("/tmp/test_prometheus", exist_ok=True)

from app import app as flask_app


@pytest.fixture
def client():
    flask_app.config["TESTING"] = True
    with flask_app.test_client() as client:
        yield client


def test_index(client):
    """Test root endpoint returns service info."""
    resp = client.get("/")
    assert resp.status_code == 200
    data = resp.get_json()
    assert data["service"] == "python-app"
    assert "version" in data


def test_health(client):
    """Liveness probe always returns 200."""
    resp = client.get("/health")
    assert resp.status_code == 200
    assert resp.get_json()["status"] == "healthy"


def test_ready(client):
    """Readiness probe returns 200."""
    resp = client.get("/ready")
    assert resp.status_code == 200
    assert resp.get_json()["status"] == "ready"


def test_get_items(client):
    """List endpoint returns items."""
    resp = client.get("/api/v1/items")
    assert resp.status_code == 200
    data = resp.get_json()
    assert "items" in data
    assert data["count"] == 3


def test_get_item_found(client):
    """Single item returns correct data."""
    resp = client.get("/api/v1/items/1")
    assert resp.status_code == 200
    assert resp.get_json()["id"] == 1


def test_get_item_not_found(client):
    """Missing item returns 404."""
    resp = client.get("/api/v1/items/999")
    assert resp.status_code == 404


def test_metrics_endpoint(client):
    """Prometheus metrics endpoint returns valid content."""
    resp = client.get("/metrics")
    assert resp.status_code == 200
    assert b"http_requests_total" in resp.data
