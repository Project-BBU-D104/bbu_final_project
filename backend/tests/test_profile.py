import asyncio
from datetime import datetime, timezone

import pytest
from fastapi import FastAPI, HTTPException
from pydantic import ValidationError

from app.models.role import Role
from app.models.user import User
from app.routes.profile import profile as profile_routes
from app.routes.profile.profile import router as profile_router
from app.schemas.user.user import PasswordChange, PasswordVerify, ProfileUpdate
from app.security import get_current_user, hash_password, verify_password


def make_cashier(session, password="secret123"):
    role = Role(name="Cashier", description="", is_active=True)
    session.add(role)
    session.commit()
    session.refresh(role)

    user = User(
        name="Cashier",
        email="cashier@example.com",
        password=hash_password(password),
        role_id=role.id,
        phone="010000000",
        photo="old.png",
        is_active=True,
        updated_at=datetime(2020, 1, 1, tzinfo=timezone.utc),
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    return user


@pytest.fixture
def cashier(session):
    return make_cashier(session)


@pytest.fixture
def cleared_namespaces(monkeypatch):
    calls = []

    async def fake_clear(namespace=None):
        calls.append(namespace)

    monkeypatch.setattr(profile_routes.FastAPICache, "clear", fake_clear)
    return calls


def test_self_update_changes_only_profile_fields(
    session, cashier, cleared_namespaces
):
    original_role_id = cashier.role_id
    original_updated_at = cashier.updated_at

    # Extra privileged fields are accepted as input but ignored by the schema.
    profile = ProfileUpdate.model_validate(
        {
            "name": "  Updated Name  ",
            "email": "new@example.com",
            "phone": "099999999",
            "photo": "new.png",
            "role_id": 999,
            "is_active": False,
        }
    )
    assert profile.model_dump().keys() == {"name", "email", "phone", "photo"}

    result = asyncio.run(
        profile_routes.update_my_profile(
            profile,
            session=session,
            current_user=cashier,
        )
    )

    assert result.name == "Updated Name"
    assert result.email == "new@example.com"
    assert result.phone == "099999999"
    assert result.photo == "new.png"

    stored = session.get(User, cashier.id)
    session.refresh(stored)
    assert stored.name == "Updated Name"
    assert stored.role_id == original_role_id
    assert stored.is_active is True
    assert stored.updated_at > original_updated_at
    assert cleared_namespaces == ["users"]


def test_self_update_rejects_a_name_used_by_another_account(
    session, cashier, cleared_namespaces
):
    other = User(
        name="Taken",
        email="taken@example.com",
        password=hash_password("secret123"),
        role_id=cashier.role_id,
        phone="",
        photo="",
        is_active=True,
    )
    session.add(other)
    session.commit()

    profile = ProfileUpdate(
        name="Taken",
        email="taken@example.com",
        phone="",
        photo="",
    )
    with pytest.raises(HTTPException) as error:
        asyncio.run(
            profile_routes.update_my_profile(
                profile,
                session=session,
                current_user=cashier,
            )
        )

    assert error.value.status_code == 409
    stored = session.get(User, cashier.id)
    session.refresh(stored)
    assert stored.name == "Cashier"
    assert cleared_namespaces == []


def test_self_update_rejects_blank_name(session, cashier):
    # FastAPI maps this ValidationError to HTTP 422.
    with pytest.raises(ValidationError):
        ProfileUpdate.model_validate(
            {
                "name": "   ",
                "email": "new@example.com",
                "phone": "",
                "photo": "",
            }
        )


def test_verify_password_with_correct_current_password(cashier):
    result = asyncio.run(
        profile_routes.verify_my_password(
            PasswordVerify(current_password="secret123"),
            current_user=cashier,
        )
    )

    assert result["message"] == "Password verified."
    assert verify_password("secret123", cashier.password)


def test_verify_password_with_wrong_current_password(cashier):
    with pytest.raises(HTTPException) as error:
        asyncio.run(
            profile_routes.verify_my_password(
                PasswordVerify(current_password="wrong-password"),
                current_user=cashier,
            )
        )

    assert error.value.status_code == 400
    assert error.value.detail == "Current password is incorrect"


def test_change_password_with_correct_current_password(session, cashier):
    result = asyncio.run(
        profile_routes.change_my_password(
            PasswordChange(
                current_password="secret123",
                new_password="newpass123",
            ),
            session=session,
            current_user=cashier,
        )
    )

    assert result["message"] == "Password changed successfully."
    stored = session.get(User, cashier.id)
    session.refresh(stored)
    assert verify_password("newpass123", stored.password)
    assert not verify_password("secret123", stored.password)


def test_change_password_with_wrong_current_password(session, cashier):
    session.refresh(cashier)
    original_hash = cashier.password

    with pytest.raises(HTTPException) as error:
        asyncio.run(
            profile_routes.change_my_password(
                PasswordChange(
                    current_password="wrong-password",
                    new_password="newpass123",
                ),
                session=session,
                current_user=cashier,
            )
        )

    assert error.value.status_code == 400
    assert error.value.detail == "Current password is incorrect"
    stored = session.get(User, cashier.id)
    session.refresh(stored)
    assert stored.password == original_hash


def test_change_password_rejects_short_new_password(session, cashier):
    # FastAPI maps this ValidationError to HTTP 422.
    with pytest.raises(ValidationError):
        PasswordChange(current_password="secret123", new_password="short")


def test_read_my_profile_returns_current_role_permissions(session, cashier):
    cashier.role.permissions = {"category": "full"}
    session.add(cashier.role)
    session.commit()
    session.refresh(cashier)

    result = profile_routes.read_my_profile(current_user=cashier)

    assert result["role"] == "Cashier"
    assert result["permissions"]["category"] == "full"


def test_read_my_profile_reflects_role_and_override_updates(session):
    from fastapi.testclient import TestClient

    import main as backend_main
    from app.crud.role.role import update_role
    from app.crud.user.user import update_user
    from app.schemas.role.role import RoleUpdate
    from app.schemas.user.user import UserCreate
    from app.security import create_access_token
    from database import get_session

    role = Role(name="Cashier", permissions={"category": "view"}, is_active=True)
    session.add(role)
    session.commit()
    session.refresh(role)
    user = User(
        name="refresh",
        email="refresh@example.com",
        password=hash_password("secret"),
        role_id=role.id,
        phone=None,
        photo=None,
        is_active=True,
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    token = create_access_token({"sub": str(user.id)})
    headers = {"Authorization": f"Bearer {token}"}

    backend_main.app.dependency_overrides[get_session] = lambda: session
    try:
        with TestClient(backend_main.app) as client:
            first = client.get("/profile/me", headers=headers)
            assert first.status_code == 200
            assert first.json()["permissions"] == {"category": "view"}

            update_role(session, role.id, RoleUpdate(permissions={"report": "view"}))
            second = client.get("/profile/me", headers=headers)
            assert second.json()["permissions"] == {"report": "view"}

            update_user(
                session,
                user.id,
                UserCreate(
                    name=user.name,
                    email=user.email,
                    password="",
                    is_active=True,
                    role_id=role.id,
                    phone=None,
                    photo=None,
                    permissions={"report": "none", "sale": "edit"},
                ),
            )
            third = client.get("/profile/me", headers=headers)
            assert third.json()["permissions"] == {"sale": "edit"}
    finally:
        backend_main.app.dependency_overrides.clear()


def test_profile_routes_require_jwt_user_not_admin_role(session, cashier):
    app = FastAPI()
    app.include_router(profile_router)

    routes = {route.path: route for route in app.routes if hasattr(route, "path")}
    for path in (
        "/profile/me",
        "/profile/verify-password/",
        "/profile/change-password/",
    ):
        calls = [dependency.call for dependency in routes[path].dependant.dependencies]
        assert get_current_user in calls
