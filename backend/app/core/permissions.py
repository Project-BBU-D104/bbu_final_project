"""Admin-managed module permissions.

Each role and user stores a JSON map of module -> level. Levels are ordered:
none < view < edit < full. User entries override the role's level for that
module ("none" explicitly revokes a role permission).
"""

from typing import Any, Optional

from fastapi import HTTPException

LEVELS = ("none", "view", "edit", "full")
LEVEL_RANK = {"none": 0, "view": 1, "edit": 2, "full": 3}

PERMISSION_MODULES = (
    "supplier",
    "customer",
    "unit",
    "category",
    "product",
    "warehouse",
    "stock_adjustment",
    "stock_transfer",
    "purchase",
    "purchase_request",
    "purchase_payment",
    "sale",
    "report",
    "role",
    "user",
    "system_configuration",
    "currency",
    "payment_type",
    "audit_logs",
)

_SUPERVISOR_VIEW = (
    "supplier",
    "customer",
    "unit",
    "category",
    "product",
    "warehouse",
    "stock_adjustment",
    "stock_transfer",
    "purchase",
    "purchase_request",
    "purchase_payment",
    "sale",
    "report",
    "system_configuration",
    "currency",
    "payment_type",
    "audit_logs",
)

_STOCK_MANAGER = {
    "supplier": "full",
    "unit": "view",
    "category": "full",
    "product": "full",
    "warehouse": "full",
    "stock_adjustment": "full",
    "stock_transfer": "full",
    "purchase": "full",
    # Edit (not full) allows request/item edits but keeps approval and deleting
    # the request admin-only until an admin grants full.
    "purchase_request": "edit",
    "purchase_payment": "full",
    "system_configuration": "view",
    "currency": "view",
    "payment_type": "view",
}

_CASHIER = {
    "customer": "full",
    "unit": "view",
    "category": "view",
    "product": "view",
    "sale": "full",
    "system_configuration": "view",
    "currency": "view",
    "payment_type": "view",
}

DEFAULT_ROLE_PERMISSIONS = {
    "admin": {module: "full" for module in PERMISSION_MODULES},
    "owner": {module: "full" for module in PERMISSION_MODULES},
    "supervisor": {module: "view" for module in _SUPERVISOR_VIEW},
    "stock manager": dict(_STOCK_MANAGER),
    "cashier": dict(_CASHIER),
}


def default_role_permissions(role_name: str) -> dict[str, str]:
    return dict(DEFAULT_ROLE_PERMISSIONS.get((role_name or "").strip().lower(), {}))


def validate_permission_map(value: Optional[dict[str, Any]]) -> Optional[dict[str, str]]:
    if value is None:
        return None
    if not isinstance(value, dict):
        raise ValueError("permissions must be an object of module -> level")
    clean: dict[str, str] = {}
    for module, level in value.items():
        if module not in PERMISSION_MODULES:
            raise ValueError(f"Unknown permission module: {module}")
        if level not in LEVELS:
            raise ValueError(f"Invalid permission level: {level}")
        clean[module] = level
    return clean


ADMIN_MODULES = ("role", "user")


def _role_map(role) -> dict[str, str]:
    role_permissions = getattr(role, "permissions", None)
    if isinstance(role_permissions, dict):
        return role_permissions
    # Only NULL means a legacy role; stored non-dict data fails closed.
    if role is not None and role_permissions is None:
        return default_role_permissions(getattr(role, "name", ""))
    return {}


def _apply_overrides(role_map: dict[str, str], overrides) -> dict[str, str]:
    result = {
        module: level
        for module, level in role_map.items()
        if module in PERMISSION_MODULES and level in LEVEL_RANK and level != "none"
    }
    if isinstance(overrides, dict):
        for module, level in overrides.items():
            if module not in PERMISSION_MODULES or level not in LEVEL_RANK:
                continue
            if level == "none":
                result.pop(module, None)
            else:
                result[module] = level
    return result


def effective_permissions(user) -> dict[str, str]:
    return _apply_overrides(
        _role_map(getattr(user, "role", None)),
        getattr(user, "permissions", None),
    )


def has_permission(user, module: str, required: str = "view") -> bool:
    level = effective_permissions(user).get(module, "none")
    return LEVEL_RANK.get(level, 0) >= LEVEL_RANK.get(required, 1)


def count_active_admins(session, *, role_overrides=None, user_overrides=None) -> int:
    """Count active users with full access to both role and user modules."""
    from sqlmodel import select

    from app.models.role import Role
    from app.models.user import User

    role_overrides = role_overrides or {}
    user_overrides = user_overrides or {}
    roles = {role.id: role for role in session.exec(select(Role)).all()}
    roles.update(role_overrides)

    count = 0
    for user in session.exec(select(User)).all():
        proposed_user = user_overrides.get(user.id, user)
        if not getattr(proposed_user, "is_active", False):
            continue
        role = roles.get(proposed_user.role_id)
        if role is None or getattr(role, "is_active", True) is False:
            continue
        permissions = _apply_overrides(
            _role_map(role), getattr(proposed_user, "permissions", None)
        )
        if all(permissions.get(module) == "full" for module in ADMIN_MODULES):
            count += 1
    return count


def ensure_admin_access_remains(session, *, role_overrides=None, user_overrides=None):
    # Only block changes that actually remove the last admin path; installations
    # with no admin user yet (fresh DB, legacy data) keep working.
    if count_active_admins(session) == 0:
        return
    if (
        count_active_admins(
            session,
            role_overrides=role_overrides,
            user_overrides=user_overrides,
        )
        == 0
    ):
        raise HTTPException(
            status_code=409,
            detail=(
                "At least one active user must keep full access to role and "
                "user management"
            ),
        )
