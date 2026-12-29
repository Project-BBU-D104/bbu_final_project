import pytest
from fastapi import Depends, FastAPI
from fastapi.testclient import TestClient
from pydantic import ValidationError
from sqlmodel import select

from app.core.permissions import (
    PERMISSION_MODULES,
    effective_permissions,
    has_permission,
)
from app.crud.role.role import create_role, get_all_role, get_role, update_role
from app.crud.user.user import create_user, get_user, update_user
from app.models.role import Role
from app.models.user import User
from app.schemas.role.role import RoleCreate, RoleUpdate
from app.schemas.user.user import UserCreate
from app.security import hash_password, require_permission


def test_role_defaults_and_user_override():
    role = Role(name="Cashier")
    user = User(
        name="c",
        role=role,
        permissions={"product": "full", "sale": "none"},
    )

    assert effective_permissions(user)["product"] == "full"
    assert "sale" not in effective_permissions(user)
    assert has_permission(user, "product", "full")
    assert not has_permission(user, "sale", "view")
    assert has_permission(user, "customer", "full")
    assert not has_permission(user, "role", "view")


def test_stored_role_permissions_override_name_defaults():
    role = Role(name="Admin", permissions={"product": "view"})
    user = User(name="a", role=role)

    assert effective_permissions(user) == {"product": "view"}
    assert has_permission(user, "product", "view")
    assert not has_permission(user, "product", "edit")


def test_permission_schema_rejects_unknown_modules_and_levels():
    with pytest.raises(ValidationError):
        RoleCreate(name="X", is_active=True, permissions={"unknown": "view"})
    with pytest.raises(ValidationError):
        RoleCreate(name="X", is_active=True, permissions={"product": "owner"})


def test_role_crud_roundtrips_permissions_and_materializes_defaults(session):
    admin = session.exec(select(Role).where(Role.name == "Admin")).first()
    if admin is None:
        admin = create_role(session, RoleCreate(name="Admin", is_active=True))
    loaded = get_role(session, admin.id)
    assert loaded.permissions["product"] == "full"
    assert set(loaded.permissions) == set(PERMISSION_MODULES)

    updated = update_role(
        session,
        loaded.id,
        RoleUpdate(permissions={"product": "view"}),
    )
    assert updated.permissions == {"product": "view"}

    created = create_role(
        session,
        RoleCreate(
            name="Viewer",
            is_active=True,
            permissions={"product": "view", "sale": "edit"},
        ),
    )
    assert {r.name: r for r in get_all_role(session)}["Viewer"].permissions == {
        "product": "view",
        "sale": "edit",
    }


def test_user_crud_roundtrips_overrides(session):
    role = Role(name="Cashier", permissions={"product": "view"})
    session.add(role)
    session.commit()
    session.refresh(role)

    payload = UserCreate(
        name="u",
        email="u@example.com",
        password="secret",
        is_active=True,
        role_id=role.id,
        phone=None,
        photo=None,
        permissions={"product": "edit"},
    )
    created = create_user(session, payload)
    assert get_user(session, created.id).permissions == {"product": "edit"}

    # Omitting overrides on update keeps them.
    keep = UserCreate(
        name="u",
        email="new@example.com",
        password="",
        is_active=True,
        role_id=role.id,
        phone=None,
        photo=None,
    )
    update_user(session, created.id, keep)
    assert get_user(session, created.id).permissions == {"product": "edit"}

    clear = UserCreate(
        name="u",
        email="new@example.com",
        password="",
        is_active=True,
        role_id=role.id,
        phone=None,
        photo=None,
        permissions={},
    )
    update_user(session, created.id, clear)
    assert get_user(session, created.id).permissions == {}


@pytest.mark.parametrize(
    "level,get_ok,post_ok,delete_ok",
    [
        ("none", False, False, False),
        ("view", True, False, False),
        ("edit", True, True, False),
        ("full", True, True, True),
    ],
)
def test_require_permission_enforces_levels(level, get_ok, post_ok, delete_ok):
    app = FastAPI()
    checker = require_permission("product")
    role = Role(name="Custom", permissions={"product": level})
    user = User(name="u", role=role)

    from app.security import get_current_user

    app.dependency_overrides[get_current_user] = lambda: user

    @app.get("/item")
    def get_item(_=Depends(checker)):
        return {}

    @app.post("/item")
    def post_item(_=Depends(checker)):
        return {}

    @app.delete("/item")
    def delete_item(_=Depends(checker)):
        return {}

    with TestClient(app) as client:
        assert (client.get("/item").status_code == 200) is get_ok
        assert (client.post("/item").status_code == 200) is post_ok
        assert (client.delete("/item").status_code == 200) is delete_ok


def test_login_response_contains_effective_permissions(session):
    from app.schemas.auth.auth import LoginRequest
    from app.services.auth_service import login

    role = Role(name="Cashier", permissions={"sale": "view"})
    session.add(role)
    session.commit()
    session.refresh(role)
    user = User(
        name="cash",
        email="cash@example.com",
        password=hash_password("secret"),
        role_id=role.id,
        is_active=True,
        permissions={"sale": "full"},
    )
    session.add(user)
    session.commit()

    result = login(LoginRequest(name="cash", password="secret"), session)
    assert result["user"]["permissions"] == {"sale": "full"}


def test_login_role_defaults_apply_when_no_role_permissions(session):
    from app.schemas.auth.auth import LoginRequest
    from app.services.auth_service import login

    role = Role(name="Cashier")
    session.add(role)
    session.commit()
    session.refresh(role)
    user = User(
        name="cash",
        email="cash@example.com",
        password=hash_password("secret"),
        role_id=role.id,
        is_active=True,
    )
    session.add(user)
    session.commit()

    result = login(LoginRequest(name="cash", password="secret"), session)
    assert result["user"]["permissions"]["sale"] == "full"
    assert result["user"]["permissions"]["product"] == "view"
    assert "role" not in result["user"]["permissions"]
    assert "user" not in result["user"]["permissions"]
