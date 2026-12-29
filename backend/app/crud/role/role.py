from sqlmodel import Session, select
from app.models.role import Role
from app.schemas.role.role import RoleCreate, RoleUpdate
from app.core.permissions import default_role_permissions
from datetime import datetime, timezone
from fastapi import HTTPException
from app.models.user import User


def _materialize_defaults(role: Role):
    # Roles created before permissions existed use the built-in defaults so
    # the admin screens show the rules that are actually enforced.
    if role is not None and role.permissions is None:
        defaults = default_role_permissions(role.name)
        if defaults:
            role.permissions = defaults
    return role


def create_role(session: Session, role: RoleCreate):
    permissions = role.permissions
    if permissions is None:
        permissions = default_role_permissions(role.name) or {}
    db_role = Role(
        name=role.name,
        description=role.description,
        is_active=role.is_active,
        permissions=dict(permissions),
    )
    session.add(db_role)
    session.commit()
    session.refresh(db_role)
    return db_role

def get_all_role(session: Session):
    roles = session.exec(select(Role)).all()
    return [_materialize_defaults(role) for role in roles]

def get_role(session: Session, role_id: int):
    return _materialize_defaults(session.get(Role, role_id))

def update_role(session: Session, role_id: int, role: RoleUpdate):
    db_role = session.get(Role, role_id)
    if db_role:
        if role.permissions is not None:
            db_role.permissions = dict(role.permissions)
        elif db_role.permissions is None:
            defaults = default_role_permissions(db_role.name)
            if defaults:
                db_role.permissions = defaults
        if role.name is not None:
            db_role.name = role.name
        if role.description is not None:
            db_role.description = role.description
        if role.is_active is not None:
            db_role.is_active = role.is_active

        db_role.updated_at = role.updated_at or datetime.now(timezone.utc)
        session.add(db_role)
        session.commit()
        session.refresh(db_role)
    return db_role

def delete_role(session: Session, role_id: int):

    if(not session.get(Role, role_id)):
        raise HTTPException(status_code=404, detail="Role not found")
    
    role = session.get(Role, role_id)

    # Check if any user is using this role
    user = session.exec(
        select(User).where(User.role_id == role_id)
    ).first()

    if user:
        raise HTTPException(
            status_code=400,
            detail=f"Cannot delete role '{role.name}' because it is being used by a user."
        )

    # delete role
    if role:
        session.delete(role)
        session.commit()
    return {
        "message": f"Role '{role.name}' deleted successfully.",
        "role": role
    }
