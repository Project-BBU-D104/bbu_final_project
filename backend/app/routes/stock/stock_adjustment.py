from fastapi import APIRouter, Depends, HTTPException
from fastapi_cache import FastAPICache
from fastapi_cache.decorator import cache
from sqlmodel import Session
from database import get_session
from app.schemas.stock.stock_adjustment import StockAdjustmentCreate,StockAdjustmentRead,StockAdjustmentUpdate
from app.crud.stock.stock_adjustment import  create_stock_adjustment, get_all_stock_adjustments, get_stock_adjustments, update_stock_adjustment, delete_stock_adjustment
from app.core.cache import clear_stock_caches
from app.security import require_roles

router = APIRouter(prefix="/stock_adjustment", tags=["stock_adjustment"])

CACHE_NS = "stock_adjustment"
CACHE_TTL = 60  # seconds
require_adjustment_access = require_roles("Admin", "Stock Manager", read_only=("Supervisor",))

@router.post("/", response_model=StockAdjustmentRead)
async def create_new_stock_adjustment(stock_adjustment: StockAdjustmentCreate, session: Session = Depends(get_session), user=Depends(require_adjustment_access)):
    if stock_adjustment.user_id != user.id:
        raise HTTPException(status_code=403, detail="The adjustment user does not match the signed-in user.")
    result = create_stock_adjustment(session, stock_adjustment)
    await FastAPICache.clear(namespace=CACHE_NS)
    await clear_stock_caches()
    return result

@router.get("/", response_model=list[StockAdjustmentRead])
@cache(expire=CACHE_TTL, namespace=CACHE_NS)
async def read_stock_adjustments(session: Session = Depends(get_session), user=Depends(require_adjustment_access)):
    return get_all_stock_adjustments(session)

@router.get("/{stock_adjustment_id}", response_model=StockAdjustmentRead)
@cache(expire=CACHE_TTL, namespace=CACHE_NS)
async def read_stock_adjustment(stock_adjustment_id: int, session: Session = Depends(get_session), user=Depends(require_adjustment_access)):
    return get_stock_adjustments(session, stock_adjustment_id)

@router.put("/{stock_adjustment_id}", response_model=StockAdjustmentRead)
async def updatestock_adjustment_route(stock_adjustment_id: int, stock_adjustment: StockAdjustmentUpdate, session: Session = Depends(get_session), user=Depends(require_adjustment_access)):
    result = update_stock_adjustment(session, stock_adjustment_id, stock_adjustment)
    await FastAPICache.clear(namespace=CACHE_NS)
    await clear_stock_caches()
    return result

@router.delete("/{stock_adjustment_id}")
async def delete_stock_adjustment_route(stock_adjustment_id: int, session: Session = Depends(get_session), user=Depends(require_adjustment_access)):
    result = delete_stock_adjustment(session, stock_adjustment_id)
    await FastAPICache.clear(namespace=CACHE_NS)
    await clear_stock_caches()
    return result