import math
from datetime import datetime, timedelta, timezone

from fastapi import HTTPException
from sqlmodel import Session, select
from sqlalchemy.orm import joinedload

from app.core.permissions import effective_permissions
from app.models.user import User
from app.schemas.auth.auth import LoginRequest
from app.security import verify_password, create_access_token

MAX_FAILED_ATTEMPTS = 5
BASE_LOCKOUT_SECONDS = 60
MAX_LOCKOUT_SECONDS = 3600


def _as_utc(value: datetime) -> datetime:
    # MySQL returns naive datetimes; stored lockouts are UTC.
    if value.tzinfo is None:
        return value.replace(tzinfo=timezone.utc)
    return value.astimezone(timezone.utc)


def _lockout_exception(locked_until: datetime, now: datetime) -> HTTPException:
    remaining = max(1, math.ceil((locked_until - now).total_seconds()))
    return HTTPException(
        status_code=429,
        detail="Too many failed attempts. Try again later.",
        headers={"Retry-After": str(remaining)},
    )


def login(request: LoginRequest, session: Session):

    now = datetime.now(timezone.utc)
    user = session.exec(
        select(User)
        .where(User.name == request.name)
        .options(joinedload(User.role))
    ).first()

    # User not found
    if user is None:
        raise HTTPException(
            status_code=401,
            detail="Invalid name or password",
        )

    if user.locked_until is not None and _as_utc(user.locked_until) > now:
        raise _lockout_exception(_as_utc(user.locked_until), now)

    # Verify password
    if not verify_password(
        request.password,
        user.password,
    ):
        # A previous lockout has expired; start a fresh attempt window.
        if user.locked_until is not None:
            user.locked_until = None
            user.failed_login_attempts = 0
        user.failed_login_attempts += 1
        if user.failed_login_attempts >= MAX_FAILED_ATTEMPTS:
            user.failed_login_attempts = 0
            user.lockout_count += 1
            duration = min(
                BASE_LOCKOUT_SECONDS * 2 ** (user.lockout_count - 1),
                MAX_LOCKOUT_SECONDS,
            )
            user.locked_until = now + timedelta(seconds=duration)
            session.add(user)
            session.commit()
            raise HTTPException(
                status_code=429,
                detail="Too many failed attempts. Try again later.",
                headers={"Retry-After": str(duration)},
            )
        session.add(user)
        session.commit()
        raise HTTPException(
            status_code=401,
            detail="Invalid name or password",
        )

    if (
        user.failed_login_attempts
        or user.lockout_count
        or user.locked_until is not None
    ):
        user.failed_login_attempts = 0
        user.lockout_count = 0
        user.locked_until = None
        session.add(user)
        session.commit()

    # Create access token
    token = create_access_token(
        {
            "sub": str(user.id)
        }
    )

    # Return login response
    return {
        "access_token": token,
        "token_type": "bearer",
        "user": {
            "id": user.id,
            "name": user.name,
            "email": user.email,
            "role": user.role.name,
            "permissions": effective_permissions(user),
            "system_configuration_id": user.system_configuration_id,
            "phone": user.phone,
            "photo": user.photo
        },
    }
