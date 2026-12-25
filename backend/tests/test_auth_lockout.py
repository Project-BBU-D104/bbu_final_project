from datetime import datetime, timedelta, timezone

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from app.models.role import Role
from app.models.user import User
from app.routes.auth.auth import router as auth_router
from app.schemas.auth.auth import LoginRequest
from app.security import hash_password
from app.services.auth_service import login
from database import get_session


def make_user(session, password="secret"):
    role = Role(name="Cashier", description="", is_active=True)
    session.add(role)
    session.commit()
    session.refresh(role)

    user = User(
        name="staff",
        email="staff@example.com",
        password=hash_password(password),
        role_id=role.id,
        phone="010000000",
        photo=None,
        is_active=True,
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    return user


def fail_login(session, password="wrong"):
    with pytest.raises(HTTPException) as exc:
        login(LoginRequest(name="staff", password=password), session)
    return exc.value


def expire_lockout(session, user):
    user.locked_until = datetime.now(timezone.utc) - timedelta(seconds=1)
    session.add(user)
    session.commit()


def test_five_wrong_passwords_lock_for_one_minute(session):
    user = make_user(session)
    for _ in range(4):
        assert fail_login(session).status_code == 401

    locked = fail_login(session)
    assert locked.status_code == 429
    assert locked.headers["Retry-After"] == "60"
    session.refresh(user)
    assert user.lockout_count == 1
    assert user.failed_login_attempts == 0
    assert user.locked_until is not None

    # Even the correct password is rejected while locked.
    blocked = fail_login(session, "secret")
    assert blocked.status_code == 429
    assert blocked.headers["Retry-After"] == "60"


def test_lockouts_double_and_cap_at_one_hour(session):
    user = make_user(session)
    for seconds in [60, 120, 240, 480, 960, 1920, 3600, 3600]:
        if user.lockout_count:
            expire_lockout(session, user)
        for _ in range(4):
            assert fail_login(session).status_code == 401
        locked = fail_login(session)
        assert locked.status_code == 429
        assert locked.headers["Retry-After"] == str(seconds)
        session.refresh(user)


def test_success_resets_counter_and_lockout_level(session):
    user = make_user(session)
    for _ in range(2):
        fail_login(session)

    login(LoginRequest(name="staff", password="secret"), session)
    session.refresh(user)
    assert user.failed_login_attempts == 0
    assert user.lockout_count == 0
    assert user.locked_until is None

    # Lock once, let it expire, then succeed: escalation resets.
    for _ in range(5):
        fail_login(session)
    expire_lockout(session, user)
    login(LoginRequest(name="staff", password="secret"), session)
    session.refresh(user)
    assert user.lockout_count == 0

    for _ in range(4):
        assert fail_login(session).status_code == 401
    assert fail_login(session).headers["Retry-After"] == "60"


def test_login_route_returns_retry_after_header(session):
    make_user(session)
    app = FastAPI()
    app.include_router(auth_router)
    app.dependency_overrides[get_session] = lambda: session
    client = TestClient(app)

    response = None
    for _ in range(5):
        response = client.post(
            "/auth/login/", json={"name": "staff", "password": "wrong"}
        )
    assert response.status_code == 429
    assert response.headers["retry-after"] == "60"
