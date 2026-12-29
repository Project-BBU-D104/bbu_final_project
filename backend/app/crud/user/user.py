from datetime import datetime, timezone
from types import SimpleNamespace

from fastapi import HTTPException
from sqlmodel import Session, select
from sqlalchemy.orm import joinedload
from app.core.permissions import (
    LEVEL_RANK,
    PERMISSION_MODULES,
    default_role_permissions,
    effective_permissions,
    ensure_admin_access_remains,
    has_permission,
)
from app.models.role import Role
from app.models.user import User
from app.schemas.user.user import (
    PasswordChange,
    PasswordVerify,
    ProfileUpdate,
    UserCreate,
)

from app.security import hash_password, verify_password


def _has_full_access(current_user, module: str) -> bool:
    return current_user is None or has_permission(current_user, module, "full")


def _role_permissions(role: Role) -> dict[str, str]:
    if isinstance(role.permissions, dict):
        return role.permissions
    if role.permissions is None:
        return default_role_permissions(role.name)
    return {}


def _ensure_role_not_above_caller(current_user, role: Role):
    assigned = _role_permissions(role)
    caller = effective_permissions(current_user)
    for module in PERMISSION_MODULES:
        if LEVEL_RANK.get(assigned.get(module, "none"), 0) > LEVEL_RANK.get(
            caller.get(module, "none"), 0
        ):
            raise HTTPException(
                status_code=403,
                detail="Cannot assign a role with higher permissions than your own",
            )


def create_user(session: Session, user: UserCreate, current_user=None):
    role = session.get(Role, user.role_id)
    if role is None:
        raise HTTPException(status_code=404, detail="Role not found")
    if not _has_full_access(current_user, "user"):
        if user.permissions:
            raise HTTPException(
                status_code=403,
                detail="Editing user permissions requires full permission",
            )
        _ensure_role_not_above_caller(current_user, role)
    db_user = User(
        name=user.name,
        email=user.email,
        password=hash_password(user.password),
        is_active=user.is_active,
        role_id=user.role_id,
        system_configuration_id=user.system_configuration_id,
        phone=user.phone,
        photo=user.photo,
        permissions=dict(user.permissions) if user.permissions is not None else None,
    )
    session.add(db_user)
    session.commit()
    session.refresh(db_user)
    return db_user

def get_all_users(session: Session):
    return session.exec(
        select(User).options(joinedload(User.role))
    ).all()

def get_user(session: Session, user_id: int):
    # Load the role eagerly: fastapi_cache encodes the returned ORM object
    # before FastAPI's response_model runs, so a lazily-loaded relationship
    # would be missing from the cached payload and the next cache hit would
    # fail response validation ("role: Field required").
    return session.exec(
        select(User).options(joinedload(User.role)).where(User.id == user_id)
    ).first()

def update_user(session: Session, user_id: int, user: UserCreate, current_user=None):
    db_user = session.get(User, user_id)
    if db_user:
        role = session.get(Role, user.role_id)
        if role is None:
            raise HTTPException(status_code=404, detail="Role not found")
        if not _has_full_access(current_user, "user"):
            if user.role_id != db_user.role_id:
                raise HTTPException(
                    status_code=403,
                    detail="Changing user role requires full permission",
                )
            existing = (
                db_user.permissions if isinstance(db_user.permissions, dict) else {}
            )
            requested = (
                dict(user.permissions) if user.permissions is not None else existing
            )
            if requested != existing:
                raise HTTPException(
                    status_code=403,
                    detail="Editing user permissions requires full permission",
                )
            if user.password and user.password.strip():
                raise HTTPException(
                    status_code=403,
                    detail="Changing password requires full permission",
                )
            if user.is_active != db_user.is_active:
                raise HTTPException(
                    status_code=403,
                    detail="Changing active status requires full permission",
                )
            if (
                user.system_configuration_id is not None
                and user.system_configuration_id != db_user.system_configuration_id
            ):
                raise HTTPException(
                    status_code=403,
                    detail="Changing system configuration requires full permission",
                )
        proposed_permissions = (
            dict(user.permissions)
            if user.permissions is not None
            else db_user.permissions
        )
        ensure_admin_access_remains(
            session,
            user_overrides={
                db_user.id: SimpleNamespace(
                    is_active=user.is_active,
                    role_id=user.role_id,
                    permissions=proposed_permissions,
                )
            },
        )
        db_user.name = user.name
        db_user.email = user.email
        # A blank password means "keep the stored one" (the edit form never
        # receives it), so an admin editing contacts cannot wipe the login.
        if user.password and user.password.strip():
            db_user.password = hash_password(user.password)
        db_user.is_active = user.is_active
        db_user.phone = user.phone
        db_user.photo = user.photo
        db_user.role_id = user.role_id
        if user.system_configuration_id is not None:
            db_user.system_configuration_id = user.system_configuration_id
        if user.permissions is not None:
            db_user.permissions = dict(user.permissions)

        session.add(db_user)
        session.commit()
        session.refresh(db_user)
    return db_user

def delete_user(session: Session, user_id: int):
    user = session.get(User, user_id)
    if user:
        ensure_admin_access_remains(
            session,
            user_overrides={
                user.id: SimpleNamespace(
                    is_active=False,
                    role_id=user.role_id,
                    permissions=None,
                )
            },
        )
        session.delete(user)
        session.commit()
    return {
        "message": "User deleted successfully.",
        "user": user
    }

def update_profile(session: Session, current_user: User, profile: ProfileUpdate):
    # `name` is the login identifier (auth_service matches on it), so a
    # self-service rename must not take an account that already exists.
    duplicate = session.exec(
        select(User).where(
            User.name == profile.name,
            User.id != current_user.id,
        )
    ).first()
    if duplicate is not None:
        raise HTTPException(
            status_code=409,
            detail="Name is already in use",
        )

    current_user.name = profile.name
    current_user.email = profile.email
    current_user.phone = profile.phone
    current_user.photo = profile.photo
    current_user.updated_at = datetime.now(timezone.utc)

    session.add(current_user)
    session.commit()
    session.refresh(current_user)
    return current_user

def _reject_wrong_current_password(current_user: User, current_password: str):
    if not verify_password(current_password, current_user.password):
        raise HTTPException(
            status_code=400,
            detail="Current password is incorrect",
        )

def verify_current_password(current_user: User, passwords: PasswordVerify):
    _reject_wrong_current_password(current_user, passwords.current_password)
    return {"message": "Password verified."}

def change_password(session: Session, current_user: User, passwords: PasswordChange):
    _reject_wrong_current_password(current_user, passwords.current_password)

    current_user.password = hash_password(passwords.new_password)
    current_user.updated_at = datetime.now(timezone.utc)

    session.add(current_user)
    session.commit()
    return {"message": "Password changed successfully."}