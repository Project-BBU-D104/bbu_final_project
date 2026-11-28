from fastapi import APIRouter, Depends, HTTPException
from fastapi_cache import FastAPICache
from fastapi_cache.decorator import cache
from sqlmodel import Session
from database import get_session
from app.schemas.sale.sale import ConvertedSaleCheckoutCreate, SaleCheckoutCreate, SaleCheckoutRead, SaleCreate, SaleRead, SaleUpdate
from app.crud.sale.sale import create_converted_sale_checkout, create_sale, create_sale_checkout, get_all_sales, get_sale, update_sale, delete_sale
from app.crud.sale.checkout import checkout_sale
from app.schemas.sale.checkout import CheckoutCreate, CheckoutReceipt
from app.models.user import User
from app.core.cache import clear_stock_caches
from app.security import get_current_user

router = APIRouter(prefix="/sale", tags=["sale"])

CACHE_NS = "sale"
CACHE_TTL = 60  # seconds


async def _clear_sale_caches():
    # Sales change warehouse quantities, so the warehouse cache is stale too.
    await FastAPICache.clear(namespace=CACHE_NS)
    await clear_stock_caches()


@router.post("/checkout/", response_model=CheckoutReceipt | SaleCheckoutRead)
async def checkout(request: CheckoutCreate | SaleCheckoutCreate, session: Session = Depends(get_session),
                   user: User = Depends(get_current_user)):
    if isinstance(request, CheckoutCreate):
        receipt = checkout_sale(session, request, user.id)
    else:
        if request.user_id != user.id:
            raise HTTPException(status_code=403, detail="The sale user does not match the signed-in user.")
        receipt = create_sale_checkout(session, request)
    await _clear_sale_caches()
    return receipt


@router.post("/checkout-converted/", response_model=SaleCheckoutRead)
async def checkout_converted_sale(
    checkout: ConvertedSaleCheckoutCreate,
    session: Session = Depends(get_session),
    user=Depends(get_current_user),
):
    if checkout.user_id != user.id:
        raise HTTPException(status_code=403, detail="The sale user does not match the signed-in user.")
    result = create_converted_sale_checkout(session, checkout)
    await _clear_sale_caches()
    return result


@router.post("/", response_model=SaleRead)
async def create_new_sale(payment: SaleCreate, session: Session = Depends(get_session)):
    result = create_sale(session, payment)
    await _clear_sale_caches()
    return result

@router.get("/", response_model=list[SaleRead])
@cache(expire=CACHE_TTL, namespace=CACHE_NS)
async def read_sales(session: Session = Depends(get_session)):
    return get_all_sales(session)

@router.get("/{sale_id}", response_model=SaleRead)
@cache(expire=CACHE_TTL, namespace=CACHE_NS)
async def read_sale(sale_id: int, session: Session = Depends(get_session)):
    sale = get_sale(session, sale_id)
    if sale is None:
        raise HTTPException(status_code=404, detail="Sale not found")
    return sale

@router.put("/{sale_id}", response_model=SaleRead)
async def update_sale_route(sale_id: int, sale: SaleUpdate, session: Session = Depends(get_session)):
    updated_sale = update_sale(session, sale_id, sale)
    if updated_sale is None:
        raise HTTPException(status_code=404, detail="Sale not found")
    await _clear_sale_caches()
    return updated_sale

@router.delete("/{sale_id}")
async def delete_sale_route(sale_id: int, session: Session = Depends(get_session)):
    deleted_sale = delete_sale(session, sale_id)
    if deleted_sale is None:
        raise HTTPException(status_code=404, detail="Sale not found")

    await _clear_sale_caches()
    return deleted_sale
