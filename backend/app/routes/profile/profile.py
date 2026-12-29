from fastapi import APIRouter, Depends
from fastapi_cache import FastAPICache
from sqlmodel import Session

from app.core.permissions import effective_permissions
from app.crud.user.user import (
    change_password,
    update_profile,
    verify_current_password,
)
from app.schemas.user.user import (
    PasswordChange,
    PasswordVerify,
    ProfileRead,
    ProfileUpdate,
)
from app.routes.users.users import CACHE_NS as USERS_CACHE_NS
from app.security import get_current_user
from database import get_session

router = APIRouter(prefix="/profile", tags=["profile"])


@router.get("/me")
def read_my_profile(current_user=Depends(get_current_user)):
    return {
        "id": current_user.id,
        "name": current_user.name,
        "email": current_user.email,
        "role": current_user.role.name,
        "permissions": effective_permissions(current_user),
        "system_configuration_id": current_user.system_configuration_id,
        "phone": current_user.phone,
        "photo": current_user.photo,
    }


@router.put("/me", response_model=ProfileRead)
async def update_my_profile(
    profile: ProfileUpdate,
    session: Session = Depends(get_session),
    current_user=Depends(get_current_user),
):
    result = update_profile(session, current_user, profile)
    await FastAPICache.clear(namespace=USERS_CACHE_NS)
    return result


@router.post("/verify-password/")
async def verify_my_password(
    passwords: PasswordVerify,
    current_user=Depends(get_current_user),
):
    return verify_current_password(current_user, passwords)


@router.post("/change-password/")
async def change_my_password(
    passwords: PasswordChange,
    session: Session = Depends(get_session),
    current_user=Depends(get_current_user),
):
    return change_password(session, current_user, passwords)
