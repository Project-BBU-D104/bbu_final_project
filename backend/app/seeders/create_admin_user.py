# PS F:\ProjectSarona\bbu_final_project\backend> python -m app.seeders.create_admin_user

import argparse
from typing import Optional

from sqlmodel import Session, select

from database import engine
from app.core.permissions import default_role_permissions
from app.models.role import Role
from app.models.system_configuration import SystemConfiguration
from app.models.user import User
from app.security import hash_password


def get_default_system_configuration(
    session: Session,
) -> SystemConfiguration:
    """Return the first system configuration, which new users are attached to."""
    configuration = session.exec(
        select(SystemConfiguration).order_by(SystemConfiguration.id)
    ).first()

    if configuration is None:
        raise RuntimeError(
            "No system configuration found. Run "
            "'python -m app.seeders.create_default_data' first."
        )

    return configuration


def create_default_user(
    session: Session,
    role_name: str,
    role_description: str,
    username: str,
    email: str,
    password: str,
    system_configuration_id: int,
    reset_permissions: bool = False,
):
    # Check role
    role = session.exec(
        select(Role).where(Role.name == role_name)
    ).first()
    defaults = default_role_permissions(role_name)

    if not role:
        role = Role(
            name=role_name,
            description=role_description,
            is_active=True,
            permissions=defaults,
        )
        session.add(role)
        session.commit()
        session.refresh(role)
    elif defaults and (role.permissions is None or reset_permissions):
        role.permissions = defaults
        if reset_permissions:
            role.is_active = True
        session.add(role)
        session.commit()
        session.refresh(role)

    # Check user
    user = session.exec(
        select(User).where(User.email == email)
    ).first()

    if not user:
        # Users seeded before emails were real have a placeholder email.
        user = session.exec(
            select(User).where(User.name == username)
        ).first()
        if user and "@" not in (user.email or ""):
            user.email = email
            session.add(user)
            session.commit()

    if not user:
        user = User(
            name=username,
            email=email,
            password=hash_password(password),
            role_id=role.id,
            system_configuration_id=system_configuration_id,
            is_active=True,
        )
        session.add(user)
        session.commit()
    elif user.system_configuration_id is None:
        # Keep existing assignments, but attach users created before
        # configurations existed.
        user.system_configuration_id = system_configuration_id
        session.add(user)
        session.commit()

    if reset_permissions:
        user.permissions = None
        user.is_active = True
        session.add(user)
        session.commit()
        session.refresh(user)

    return user


def reset_builtin_role_permissions(session: Session):
    for role in session.exec(select(Role)).all():
        defaults = default_role_permissions(role.name)
        if not defaults:
            continue
        role.permissions = defaults
        role.is_active = True
        session.add(role)
    session.commit()


def create_admin_user(
    system_configuration_id: Optional[int] = None,
    reset_permissions: bool = False,
):
    with Session(engine) as session:
        if system_configuration_id is None:
            system_configuration_id = get_default_system_configuration(session).id

        # Admin
        create_default_user(
            session=session,
            role_name="Admin",
            role_description="System Administrator",
            username="admin",
            email="admin@titimart.com",
            password="12345678",
            system_configuration_id=system_configuration_id,
            reset_permissions=reset_permissions,
        )

        # Supervisor (below Admin)
        supervisor = session.exec(select(Role).where(Role.name == "Supervisor")).first()
        if not supervisor:
            supervisor = Role(
                name="Supervisor",
                description="Supervisor",
                is_active=True,
                permissions=default_role_permissions("Supervisor"),
            )
            session.add(supervisor)
            session.commit()
        elif supervisor.permissions is None or reset_permissions:
            supervisor.permissions = default_role_permissions("Supervisor")
            if reset_permissions:
                supervisor.is_active = True
            session.add(supervisor)
            session.commit()

        # Cashier
        create_default_user(
            session=session,
            role_name="Cashier",
            role_description="Cashier",
            username="cashier",
            email="cashier@titimart.com",
            password="12345678",
            system_configuration_id=system_configuration_id,
            reset_permissions=reset_permissions,
        )

        # Stock Manager
        create_default_user(
            session=session,
            role_name="Stock Manager",
            role_description="Warehouse Stock Manager",
            username="stockmanager",
            email="stockmanager@titimart.com",
            password="12345678",
            system_configuration_id=system_configuration_id,
            reset_permissions=reset_permissions,
        )

        if reset_permissions:
            reset_builtin_role_permissions(session)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument(
        "--reset-permissions",
        action="store_true",
        help="Restore built-in role permissions and the seeded admin overrides",
    )
    args = parser.parse_args()
    print("Starting seeding process...")
    create_admin_user(reset_permissions=args.reset_permissions)
    print("Seeding completed successfully!")
