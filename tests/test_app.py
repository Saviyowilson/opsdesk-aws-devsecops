import sys
from pathlib import Path

sys.path.insert(
    0, str(Path(__file__).resolve().parents[1] / "app")
)

from app import app


def test_health():
    client = app.test_client()
    response = client.get("/health")

    assert response.status_code == 200
    assert response.json["status"] == "healthy"


def test_invalid_priority():
    client = app.test_client()

    response = client.post("/add", data={
        "title": "Test Incident",
        "description": "Testing validation",
        "priority": "Invalid"
    })

    assert response.status_code == 400


def test_invalid_status():
    client = app.test_client()

    response = client.post("/update/test-id", data={
        "status": "Invalid"
    })

    assert response.status_code == 400
