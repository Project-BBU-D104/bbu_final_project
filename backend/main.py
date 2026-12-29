# backend/main.py
from contextlib import asynccontextmanager
from fastapi import FastAPI, Depends
from fastapi.middleware.cors import CORSMiddleware
from fastapi_cache import FastAPICache
from fastapi_cache.backends.inmemory import InMemoryBackend

from app.core.cache import cache_key_builder, ORMJsonCoder
from app.routes import users_router,category_router,product_router,supplier_router,customer_router,role_router,audit_logs_router, warehouse_router,warehouse_stock_router, stock_adjustment_router, product_transfer_router, purchase_router, sale_router, sale_payment_router, telegram_router,auth_router, profile_router, currency_router, payment_type_router, unit_router, purchase_payments_router,product_transfer_item_router,recent_purchase_router,product_category_router,system_configuration_router, purchase_requests_router, purchase_request_items_router, dashboard_router
from app.security import get_current_user, require_roles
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
    (users_router, [require_roles("Admin")]),
    (role_router, [require_roles("Admin")]),
    (system_configuration_router, [require_roles("Admin", read_only=("Supervisor", "Stock Manager", "Cashier"))]),
    (currency_router, [require_roles("Admin", read_only=("Supervisor", "Stock Manager", "Cashier"))]),
    (payment_type_router, [require_roles("Admin", read_only=("Supervisor", "Stock Manager", "Cashier"))]),
    (unit_router, [require_roles("Admin", read_only=("Supervisor", "Stock Manager", "Cashier"))]),
    (category_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor", "Cashier"))]),
    (product_router, [enable_low_stock_alerts, require_roles("Admin", "Stock Manager", read_only=("Supervisor", "Cashier"))]),
    (supplier_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (customer_router, [require_roles("Admin", "Cashier", read_only=("Supervisor",))]),
    (warehouse_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (warehouse_stock_router, [enable_low_stock_alerts, require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (stock_adjustment_router, [enable_low_stock_alerts]),   # role gate stays route-level
    (product_transfer_router, [enable_low_stock_alerts, require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (product_transfer_item_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (purchase_router, [enable_low_stock_alerts, require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (purchase_payments_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (purchase_requests_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (purchase_request_items_router, [require_roles("Admin", "Stock Manager", read_only=("Supervisor",))]),
    (sale_router, [enable_low_stock_alerts, require_roles("Admin", "Cashier", read_only=("Supervisor",))]),
    (sale_payment_router, [require_roles("Admin", "Cashier", read_only=("Supervisor",))]),
    (audit_logs_router, [require_roles("Admin", read_only=("Supervisor",))]),
    (telegram_router, [require_roles("Admin")]),
    # unchanged: profile / dashboard / recent_purchase / product_category (get_current_user)
    (profile_router, [get_current_user]),
    (dashboard_router, [get_current_user]),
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
