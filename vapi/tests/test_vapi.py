import pytest
from app import app

@pytest.fixture
def client():
    app.config['TESTING'] = True
    with app.test_client() as client:
        yield client

def test_index(client):
    """Test the index route."""
    rv = client.get('/')
    assert rv.status_code == 200
    assert b'vapi-handler' in rv.data

def test_health(client):
    """Test the health check route."""
    rv = client.get('/health')
    assert rv.status_code == 200
    assert b'healthy' in rv.data

def test_webhook(client):
    """Test the webhook endpoint."""
    rv = client.post('/webhook', json={"test": "data"})
    assert rv.status_code == 200
    assert b'received' in rv.data
