from datetime import datetime, timezone

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from fastapi_cache import FastAPICache
from fastapi_cache.backends.inmemory import InMemoryBackend

from app.models.user import User
from app.models.role import Role
from app.routes.purchase.purchase_requests import router
from app.security import get_current_user
from database import get_session


@pytest.fixture
def approval_client(session):
    app = FastAPI()
    app.include_router(router)
    actor = User(name="Approving User", role=Role(name="Admin"))
    app.dependency_overrides[get_session] = lambda: session
    app.dependency_overrides[get_current_user] = lambda: actor
    FastAPICache.init(InMemoryBackend(), prefix="test-approval")
    with TestClient(app) as client:
        yield client, actor


def request_payload(seed, **overrides):
    return {
        "request_type": "purchase",
        "warehouse_id": seed["warehouse_a"].id,
        "requested_by": "Requester",
        "status": "pending",
        "reason": "Restock",
        "request_date": "2026-12-10T00:00:00Z",
        **overrides,
    }


@pytest.mark.parametrize("status", ["pending", "rejected", "approved", "Approved"])
def test_create_records_authenticated_approver_only_when_approved(
    approval_client, seed, status
):
    client, actor = approval_client
    before = datetime.now(timezone.utc)
    response = client.post(
        "/purchase_request/",
        json=request_payload(
            seed, status=status, approved_by="Forged User",
            approved_date="2000-01-01T00:00:00Z",
        ),
    )
    assert response.status_code == 200, response.text
    expected = actor.name if status.lower() == "approved" else ""
    assert response.json()["approved_by"] == expected
    if status.lower() == "approved":
        approved_date = datetime.fromisoformat(response.json()["approved_date"])
        assert before <= approved_date.replace(tzinfo=timezone.utc) <= datetime.now(timezone.utc)
    else:
        assert response.json()["approved_date"] is None


def test_create_does_not_require_manual_approver(approval_client, seed):
    client, _ = approval_client
    response = client.post("/purchase_request/", json=request_payload(seed))
    assert response.status_code == 200, response.text
    assert response.json()["approved_by"] == ""
    assert response.json()["approved_date"] is None


def test_status_transition_records_approver_and_preserves_it_on_edits(
    approval_client, seed
):
    client, actor = approval_client
    created = client.post("/purchase_request/", json=request_payload(seed))
    assert created.status_code == 200, created.text
    url = f"/purchase_request/{created.json()['id']}"

    before = datetime.now(timezone.utc)
    approved = client.put(url, json={
        "status": "approved", "approved_by": "Forged",
        "approved_date": "2000-01-01T00:00:00Z",
    })
    assert approved.status_code == 200, approved.text
    assert approved.json()["approved_by"] == "Approving User"
    approval_date = approved.json()["approved_date"]
    assert datetime.fromisoformat(approval_date).replace(tzinfo=timezone.utc) >= before

    actor.name = "Another Editor"
    for changes in [
        {"reason": "Updated reason", "approved_by": "Forged", "approved_date": "2000-01-01T00:00:00Z"},
        {"status": "Approved", "approved_by": "Forged", "approved_date": None},
    ]:
        edited = client.put(url, json=changes)
        assert edited.status_code == 200, edited.text
        assert edited.json()["approved_by"] == "Approving User"
        assert edited.json()["approved_date"] == approval_date

    pending = client.put(url, json={"status": "pending"})
    assert pending.status_code == 200, pending.text
    assert pending.json()["approved_by"] == ""
    assert pending.json()["approved_date"] is None

    reapproved = client.put(url, json={"status": "approved"})
    assert reapproved.status_code == 200, reapproved.text
    assert reapproved.json()["approved_by"] == "Another Editor"
    assert reapproved.json()["approved_date"] != approval_date


@pytest.mark.parametrize("status", ["approved", "rejected"])
def test_other_users_cannot_approve_or_reject_on_create_or_update(
    approval_client, seed, status
):
    client, actor = approval_client
    actor.role.name = "Cashier"
    forbidden = client.post("/purchase_request/", json=request_payload(seed, status=status))
    assert forbidden.status_code == 403, forbidden.text
    assert forbidden.json()["detail"] == (
        "Insufficient permission to approve or reject purchase requests."
    )

    pending = client.post("/purchase_request/", json=request_payload(seed))
    assert pending.status_code == 200, pending.text
    url = f"/purchase_request/{pending.json()['id']}"
    forbidden = client.put(url, json={"status": status})
    assert forbidden.status_code == 403, forbidden.text
    assert forbidden.json()["detail"] == (
        "Insufficient permission to approve or reject purchase requests."
    )

    edited = client.put(url, json={"reason": "Edited", "status": "pending"})
    assert edited.status_code == 200, edited.text
    assert edited.json()["status"] == "pending"
    assert edited.json()["approved_date"] is None


def test_other_users_can_edit_details_without_changing_approval(approval_client, seed):
    client, actor = approval_client
    approved = client.post("/purchase_request/", json=request_payload(seed, status="approved"))
    assert approved.status_code == 200, approved.text
    url = f"/purchase_request/{approved.json()['id']}"
    actor.role.name = "Cashier"
    forbidden = client.put(url, json={"status": "pending"})
    assert forbidden.status_code == 403, forbidden.text
    edited = client.put(url, json={"reason": "Edited", "approved_date": "2000-01-01T00:00:00Z"})
    assert edited.status_code == 200, edited.text
    assert edited.json()["approved_date"] == approved.json()["approved_date"]
    assert edited.json()["approved_by"] == approved.json()["approved_by"]


@pytest.mark.parametrize(
    "method, path",
    [("post", "/purchase_request/"), ("put", "/purchase_request/1")],
)
def test_request_writes_require_authenticated_user(seed, method, path):
    app = FastAPI()
    app.include_router(router)
    with TestClient(app) as client:
        response = getattr(client, method)(path, json=request_payload(seed))
    assert response.status_code in (401, 403)
