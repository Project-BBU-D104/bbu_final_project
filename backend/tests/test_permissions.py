import pytest
from fastapi import Depends, FastAPI, HTTPException
from fastapi.testclient import TestClient
from pydantic import ValidationError
from sqlmodel import select

from app.core.permissions import (
    PERMISSION_MODULES,
    default_role_permissions,
    effective_permissions,
    has_permission,
)
from app.crud.role.role import create_role, get_all_role, get_role, update_role
from app.crud.user.user import create_user, delete_user, get_user, update_user
from app.models.role import Role
from app.models.system_configuration import SystemConfiguration
from app.models.user import User
from app.schemas.role.role import RoleCreate, RoleUpdate
from app.schemas.user.user import UserCreate
from app.seeders.create_admin_user import create_default_user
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


@pytest.mark.parametrize(
    "level,delete_ok",
    [
        ("none", False),
        ("view", False),
        ("edit", True),
        ("full", True),
    ],
)
def test_require_permission_supports_method_overrides(level, delete_ok):
    from app.security import get_current_user

    app = FastAPI()
    checker = require_permission("purchase_request", methods={"DELETE": "edit"})
    role = Role(name="Custom", permissions={"purchase_request": level})
    user = User(name="u", role=role)
    app.dependency_overrides[get_current_user] = lambda: user

    @app.delete("/item")
    def delete_item(_=Depends(checker)):
        return {}

    with TestClient(app) as client:
        assert (client.delete("/item").status_code == 200) is delete_ok


def _make_role(session, name, permissions):
    role = Role(name=name, permissions=permissions, is_active=True)
    session.add(role)
    session.commit()
    session.refresh(role)
    return role


def _make_db_user(session, name, role, permissions=None):
    user = User(
        name=name,
        email=f"{name}@example.com",
        password="secret",
        is_active=True,
        role_id=role.id,
        phone=None,
        photo=None,
        permissions=permissions,
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    return user


def _user_payload(role_id, **overrides):
    data = {
        "name": "new-user",
        "email": "new-user@example.com",
        "password": "secret",
        "is_active": True,
        "role_id": role_id,
        "phone": None,
        "photo": None,
    }
    data.update(overrides)
    return UserCreate(**data)


def test_unknown_null_permission_role_rename_to_admin_stays_empty(session):
    role = _make_role(session, "Manager", None)
    assert role.permissions is None

    updated = update_role(session, role.id, RoleUpdate(name="Admin"))

    assert updated.permissions == {}
    user = User(name="manager", role=updated)
    assert has_permission(user, "role", "full") is False


def test_legacy_admin_rename_preserves_defaults(session):
    role = _make_role(session, "Admin", None)
    assert role.permissions is None

    updated = update_role(session, role.id, RoleUpdate(name="Renamed Admin"))

    assert updated.permissions == default_role_permissions("Admin")


def test_custom_empty_permissions_survive_rename_to_admin(session):
    role = _make_role(session, "Custom", {})

    updated = update_role(session, role.id, RoleUpdate(name="Admin"))

    assert updated.permissions == {}
    assert not has_permission(User(name="custom", role=updated), "role", "view")


def test_get_role_materializes_unknown_legacy_role_to_empty(session):
    role = _make_role(session, "Legacy Unknown", None)

    loaded = get_role(session, role.id)

    assert loaded.permissions == {}


@pytest.mark.parametrize(
    "role_name", ["Admin", "Supervisor", "Stock Manager", "Cashier"]
)
def test_legacy_known_null_roles_resolve_defaults(role_name):
    user = User(name="legacy", role=Role(name=role_name))

    assert effective_permissions(user) == default_role_permissions(role_name)


def _configuration(session, seed):
    config = SystemConfiguration(
        company_name="Main shop",
        default_currency_id=seed["currency"].id,
    )
    session.add(config)
    session.commit()
    session.refresh(config)
    return config


def test_seeder_preserves_explicit_role_permissions(session, seed):
    config = _configuration(session, seed)
    role = _make_role(session, "Admin", {"product": "view"})

    create_default_user(
        session=session,
        role_name="Admin",
        role_description="System Administrator",
        username="admin",
        email="admin@titimart.com",
        password="secret",
        system_configuration_id=config.id,
    )

    session.refresh(role)
    assert role.permissions == {"product": "view"}


def test_seeder_backfills_null_role_permissions(session, seed):
    config = _configuration(session, seed)
    role = _make_role(session, "Admin", None)

    create_default_user(
        session=session,
        role_name="Admin",
        role_description="System Administrator",
        username="admin",
        email="admin@titimart.com",
        password="secret",
        system_configuration_id=config.id,
    )

    session.refresh(role)
    assert role.permissions == default_role_permissions("Admin")


def test_user_edit_cannot_assign_higher_or_override_permissions(session):
    editor_role = _make_role(
        session, "User Manager", {"user": "edit", "product": "view"}
    )
    high_role = _make_role(
        session, "High", {"user": "full", "product": "full"}
    )
    low_role = _make_role(session, "Low", {"product": "view"})
    caller = _make_db_user(session, "caller", editor_role)

    with pytest.raises(HTTPException) as exc:
        create_user(
            session,
            _user_payload(high_role.id),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    with pytest.raises(HTTPException) as exc:
        create_user(
            session,
            _user_payload(low_role.id, permissions={"product": "full"}),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    created = create_user(
        session, _user_payload(low_role.id), current_user=caller
    )
    assert created.role_id == low_role.id

    with pytest.raises(HTTPException) as exc:
        create_user(
            session, _user_payload(999999), current_user=caller
        )
    assert exc.value.status_code in (400, 404)


def test_user_edit_cannot_escalate_self_but_can_edit_profile(session):
    editor_role = _make_role(
        session, "User Manager", {"user": "edit", "product": "view"}
    )
    high_role = _make_role(session, "High", {"user": "full", "product": "full"})
    low_role = _make_role(session, "Low", {"product": "view"})
    caller = _make_db_user(session, "caller", editor_role)

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            caller.id,
            _user_payload(high_role.id, name=caller.name, email=caller.email),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            caller.id,
            _user_payload(
                editor_role.id,
                name=caller.name,
                email=caller.email,
                permissions={"user": "full"},
            ),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    updated = update_user(
        session,
        caller.id,
        _user_payload(
            editor_role.id,
            name=caller.name,
            email="changed@example.com",
            phone="012345",
            permissions={},
        ),
        current_user=caller,
    )
    assert updated.email == "changed@example.com"
    assert updated.phone == "012345"

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            caller.id,
            _user_payload(999999, name=caller.name, email=caller.email),
            current_user=caller,
        )
    assert exc.value.status_code in (400, 404)


def test_user_edit_allows_unchanged_overrides_and_rejects_changes(session):
    editor_role = _make_role(session, "User Manager", {"user": "edit"})
    target_role = _make_role(session, "Target", {"product": "view"})
    caller = _make_db_user(session, "caller", editor_role)
    target = _make_db_user(session, "target", target_role, {"product": "view"})

    unchanged = update_user(
        session,
        target.id,
        _user_payload(
            target_role.id,
            name=target.name,
            email=target.email,
            permissions={"product": "view"},
        ),
        current_user=caller,
    )
    assert unchanged.permissions == {"product": "view"}

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            target.id,
            _user_payload(
                target_role.id,
                name=target.name,
                email=target.email,
                permissions={"product": "full"},
            ),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            target.id,
            _user_payload(
                target_role.id,
                name=target.name,
                email=target.email,
                permissions={},
            ),
            current_user=caller,
        )
    assert exc.value.status_code == 403


def test_full_user_permission_can_assign_role_and_overrides(session):
    full_permissions = {module: "full" for module in PERMISSION_MODULES}
    admin_role = _make_role(session, "Admin", full_permissions)
    target_role = _make_role(
        session, "Target", {"product": "view", "user": "edit"}
    )
    admin = _make_db_user(session, "admin", admin_role)

    created = create_user(
        session,
        _user_payload(target_role.id, permissions={"product": "full"}),
        current_user=admin,
    )
    assert created.role_id == target_role.id
    assert created.permissions == {"product": "full"}

    updated = update_user(
        session,
        created.id,
        _user_payload(
            admin_role.id,
            name=created.name,
            email=created.email,
            permissions={"product": "view"},
        ),
        current_user=admin,
    )
    assert updated.role_id == admin_role.id
    assert updated.permissions == {"product": "view"}


def test_role_edit_cannot_change_permissions_but_can_rename(session):
    editor_role = _make_role(
        session, "Role Manager", {"role": "edit", "product": "view"}
    )
    target = _make_role(session, "Custom", {"product": "view"})
    caller = _make_db_user(session, "role-caller", editor_role)

    with pytest.raises(HTTPException) as exc:
        update_role(
            session,
            target.id,
            RoleUpdate(permissions={"product": "full"}),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    updated = update_role(
        session,
        target.id,
        RoleUpdate(
            name="Renamed",
            description="Updated",
            is_active=True,
            permissions={"product": "view"},
        ),
        current_user=caller,
    )
    assert updated.name == "Renamed"
    assert updated.description == "Updated"
    assert updated.permissions == {"product": "view"}

    renamed_only = update_role(
        session,
        target.id,
        RoleUpdate(description="Again"),
        current_user=caller,
    )
    assert renamed_only.description == "Again"
    assert renamed_only.permissions == {"product": "view"}


def test_role_edit_cannot_create_role_with_permissions_or_defaults(session):
    editor_role = _make_role(session, "Role Manager", {"role": "edit"})
    caller = _make_db_user(session, "role-caller", editor_role)

    with pytest.raises(HTTPException) as exc:
        create_role(
            session,
            RoleCreate(
                name="Custom",
                is_active=True,
                permissions={"product": "view"},
            ),
            current_user=caller,
        )
    assert exc.value.status_code == 403

    created = create_role(
        session,
        RoleCreate(name="Admin", is_active=True, permissions=None),
        current_user=caller,
    )
    assert created.permissions == {}

    explicit_empty = create_role(
        session,
        RoleCreate(name="Empty", is_active=True, permissions={}),
        current_user=caller,
    )
    assert explicit_empty.permissions == {}


def test_full_role_permission_can_change_permissions(session):
    full_permissions = {module: "full" for module in PERMISSION_MODULES}
    admin_role = _make_role(session, "Admin", full_permissions)
    target = _make_role(session, "Custom", {"product": "view"})
    admin = _make_db_user(session, "admin", admin_role)

    updated = update_role(
        session,
        target.id,
        RoleUpdate(permissions={"product": "full"}),
        current_user=admin,
    )
    assert updated.permissions == {"product": "full"}

    created = create_role(
        session,
        RoleCreate(
            name="Created By Full",
            is_active=True,
            permissions={"sale": "edit"},
        ),
        current_user=admin,
    )
    assert created.permissions == {"sale": "edit"}


def _admin_role(session, name="Admin"):
    return _make_role(
        session, name, {module: "full" for module in PERMISSION_MODULES}
    )


def test_cannot_empty_last_admin_role_permissions(session):
    admin_role = _admin_role(session)
    _make_db_user(session, "admin", admin_role)

    with pytest.raises(HTTPException) as exc:
        update_role(session, admin_role.id, RoleUpdate(permissions={}))

    assert exc.value.status_code == 409
    session.refresh(admin_role)
    assert admin_role.permissions == {
        module: "full" for module in PERMISSION_MODULES
    }


def test_cannot_deactivate_last_admin_role_or_user(session):
    admin_role = _admin_role(session)
    admin = _make_db_user(session, "admin", admin_role)

    with pytest.raises(HTTPException) as exc:
        update_role(session, admin_role.id, RoleUpdate(is_active=False))
    assert exc.value.status_code == 409

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            admin.id,
            _user_payload(
                admin_role.id,
                name=admin.name,
                email=admin.email,
                is_active=False,
            ),
        )
    assert exc.value.status_code == 409

    with pytest.raises(HTTPException) as exc:
        delete_user(session, admin.id)
    assert exc.value.status_code == 409


def test_cannot_self_revoke_last_admin_role_or_user_access(session):
    admin_role = _admin_role(session)
    admin = _make_db_user(session, "admin", admin_role)

    with pytest.raises(HTTPException) as exc:
        update_user(
            session,
            admin.id,
            _user_payload(
                admin_role.id,
                name=admin.name,
                email=admin.email,
                permissions={"role": "none"},
            ),
            current_user=admin,
        )
    assert exc.value.status_code == 409

    with pytest.raises(HTTPException) as exc:
        update_role(
            session,
            admin_role.id,
            RoleUpdate(permissions={"role": "full", "user": "edit"}),
        )
    assert exc.value.status_code == 409


def test_can_revoke_own_admin_access_when_another_active_admin_remains(session):
    admin_role = _admin_role(session)
    admin = _make_db_user(session, "admin", admin_role)
    _make_db_user(session, "backup", admin_role)

    updated = update_user(
        session,
        admin.id,
        _user_payload(
            admin_role.id,
            name=admin.name,
            email=admin.email,
            permissions={"role": "none", "user": "none"},
        ),
        current_user=admin,
    )
    assert updated.permissions == {"role": "none", "user": "none"}


def test_can_downgrade_role_when_another_active_admin_remains(session):
    admin_role = _admin_role(session)
    backup_role = _admin_role(session, "Owner")
    _make_db_user(session, "admin", admin_role)
    _make_db_user(session, "backup", backup_role)

    updated = update_role(session, admin_role.id, RoleUpdate(permissions={}))

    assert updated.permissions == {}
