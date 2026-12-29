# backend/main.py
from contextlib import asynccontextmanager
from fastapi import FastAPI, Depends
from fastapi.middleware.cors import CORSMiddleware
from fastapi_cache import FastAPICache
from fastapi_cache.backends.inmemory import InMemoryBackend

from app.core.cache import cache_key_builder, ORMJsonCoder
from app.routes import users_router,category_router,product_router,supplier_router,customer_router,role_router,audit_logs_router, warehouse_router,warehouse_stock_router, stock_adjustment_router, product_transfer_router, purchase_router, sale_router, sale_payment_router, telegram_router,auth_router, profile_router, currency_router, payment_type_router, unit_router, purchase_payments_router,product_transfer_item_router,recent_purchase_router,product_category_router,system_configuration_router, purchase_requests_router, purchase_request_items_router, dashboard_router
from app.security import get_current_user, require_permission
from app.services.low_stock_alerts import enable_low_stock_alerts

@asynccontextmanager
async def lifespan(app: FastAPI):
    FastAPICache.init(
        InMemoryBackend(),
        prefix="fastapi-cache",
        key_builder=cache_key_builder,
        coder=ORMJsonCoder,
        expire=60,
    )
    yield


app = FastAPI(lifespan=lifespan)

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
    expose_headers=["Retry-After"],
)

# Include routers
app.include_router(auth_router)
for router, deps in (
    (users_router, [require_permission("user")]),
    (role_router, [require_permission("role")]),
    (system_configuration_router, [require_permission("system_configuration")]),
    (currency_router, [require_permission("currency")]),
    (payment_type_router, [require_permission("payment_type")]),
    (unit_router, [require_permission("unit")]),
    (category_router, [require_permission("category")]),
    (product_router, [enable_low_stock_alerts, require_permission("product")]),
    (supplier_router, [require_permission("supplier")]),
    (customer_router, [require_permission("customer")]),
    (warehouse_router, [require_permission("warehouse")]),
    (warehouse_stock_router, [enable_low_stock_alerts, require_permission("warehouse")]),
    (stock_adjustment_router, [enable_low_stock_alerts, require_permission("stock_adjustment")]),
    (product_transfer_router, [enable_low_stock_alerts, require_permission("stock_transfer")]),
    (product_transfer_item_router, [require_permission("stock_transfer")]),
    (purchase_router, [enable_low_stock_alerts, require_permission("purchase")]),
    (purchase_payments_router, [require_permission("purchase_payment")]),
    (purchase_requests_router, [require_permission("purchase_request")]),
    (
        purchase_request_items_router,
        [require_permission("purchase_request", methods={"DELETE": "edit"})],
    ),
    (sale_router, [enable_low_stock_alerts, require_permission("sale")]),
    (sale_payment_router, [require_permission("sale")]),
    (audit_logs_router, [require_permission("audit_logs")]),
    (telegram_router, [require_permission("system_configuration")]),
    # profile / product_category stay authenticated-only; dashboard requires
    # report; home recent endpoints require purchase/sale (see home.py).
    (profile_router, [get_current_user]),
    (dashboard_router, [require_permission("report")]),
    (recent_purchase_router, [get_current_user]),
    (product_category_router, [get_current_user]),
):
    app.include_router(router, dependencies=[Depends(d) for d in deps])

@app.get("/")
def root():
    return {"message": "Welcome to User Management API"}

@app.get("/health")
def health_check():
    return {"status": "healthy"}
