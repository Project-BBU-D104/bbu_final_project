from datetime import datetime, timezone

import pytest
from fastapi.testclient import TestClient
from sqlmodel import select

import main as backend_main
from app.models.product import Product
from app.models.purchase_requests import PurchaseRequest
from app.models.role import Role
from app.models.system_configuration import SystemConfiguration
from app.models.user import User
from app.routes.home import home as home_routes
from app.routes.telegram import telegram_router as telegram_routes
from app.security import get_current_user
from app.services import telegram_service
from database import get_session


ROLES = ("Admin", "Supervisor", "Stock Manager", "Cashier")
ALL_READERS = ("Supervisor", "Stock Manager", "Cashier")

# (name, path, write roles, read-only roles) from ROLE_PERMISSIONS_PLAN.md.
ROUTER_MATRIX = (
    ("users", "/users/", ("Admin",), ()),
    ("role", "/role/", ("Admin",), ()),
    ("system_configuration", "/system_configuration/", ("Admin",), ALL_READERS),
    ("currency", "/currency/", ("Admin",), ALL_READERS),
    ("payment_type", "/payment_type/", ("Admin",), ALL_READERS),
    ("unit", "/unit/", ("Admin",), ALL_READERS),
    ("category", "/category/", ("Admin", "Stock Manager"), ("Supervisor", "Cashier")),
    ("product", "/product/", ("Admin", "Stock Manager"), ("Supervisor", "Cashier")),
    ("supplier", "/supplier/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("customer", "/customer/", ("Admin", "Cashier"), ("Supervisor",)),
    ("warehouse", "/warehouse/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("warehouse_stock", "/warehouse_stock/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("stock_adjustment", "/stock_adjustment/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("product_transfer", "/product_transfer/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("product_transfer_item", "/product_transfer_item/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("purchase", "/purchase/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("purchase_payment", "/purchase_payment/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("purchase_request", "/purchase_request/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("purchase_request_items", "/purchase_request_items/", ("Admin", "Stock Manager"), ("Supervisor",)),
    ("sale", "/sale/", ("Admin", "Cashier"), ("Supervisor",)),
    ("sale_payment", "/sale_payment/", ("Admin", "Cashier"), ("Supervisor",)),
    ("audit_logs", "/audit_logs/", ("Admin",), ("Supervisor",)),
)

# DELETE defaults to full except where the router grants edit-level deletion.
DELETE_ROLE_OVERRIDES = {
    "purchase_request": ("Admin",),
    "purchase_request_items": ("Admin", "Stock Manager"),
}


def _make_role_user(session, role_name, config_id, permissions=None):
    role = session.exec(select(Role).where(Role.name == role_name)).first()
    if role is None:
        role = Role(name=role_name)
        session.add(role)
        session.commit()
        session.refresh(role)
    if permissions is not None:
        role.permissions = permissions
        session.add(role)
        session.commit()
        session.refresh(role)
    user = User(
        name=role_name,
        email=f"{role_name.lower().replace(' ', '')}@example.com",
        password="x",
        role_id=role.id,
        system_configuration_id=config_id,
        phone=None,
        photo=None,
        is_active=True,
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    return user


@pytest.fixture
def client_factory(session, seed, monkeypatch):
    monkeypatch.setattr(telegram_service, "BOT_TOKEN", None)
    monkeypatch.setattr(telegram_service, "CHAT_ID", None)
    monkeypatch.setattr(telegram_routes, "send_message", lambda message: None)
    monkeypatch.setattr(home_routes, "engine", session.get_bind())

    config = SystemConfiguration(
        company_name="Test shop",
        default_currency_id=seed["currency"].id,
        default_warehouse_id=seed["warehouse_a"].id,
    )
    session.add(config)
    session.commit()
    session.refresh(config)

    def make_client(role_name, permissions=None):
        backend_main.app.dependency_overrides[get_session] = lambda: session
        if role_name is None:
            backend_main.app.dependency_overrides.pop(get_current_user, None)
        else:
            user = _make_role_user(
                session, role_name, config.id, permissions=permissions
            )
            backend_main.app.dependency_overrides[get_current_user] = lambda: user
        return TestClient(backend_main.app)

    yield make_client
    backend_main.app.dependency_overrides.clear()


@pytest.mark.parametrize("role_name", ROLES)
@pytest.mark.parametrize(
    "name, path, write_roles, read_only_roles",
    ROUTER_MATRIX,
    ids=[row[0] for row in ROUTER_MATRIX],
)
def test_router_role_gates(
    client_factory, role_name, name, path, write_roles, read_only_roles
):
    can_read = role_name in write_roles or role_name in read_only_roles
    can_write = role_name in write_roles

    with client_factory(role_name) as client:
        get_response = client.get(path)
        if can_read:
            assert get_response.status_code != 403, (name, role_name, get_response.text)
        else:
            assert get_response.status_code == 403, (name, role_name, get_response.text)

        post_response = client.post(path, json={})
        if can_write:
            assert post_response.status_code != 403, (name, role_name, post_response.text)
        else:
            assert post_response.status_code == 403, (name, role_name, post_response.text)

        delete_roles = DELETE_ROLE_OVERRIDES.get(name, write_roles)
        delete_response = client.delete(f"{path.rstrip('/')}/999999")
        if role_name in delete_roles:
            assert delete_response.status_code != 403, (
                name,
                role_name,
                delete_response.text,
            )
        else:
            assert delete_response.status_code == 403, (
                name,
                role_name,
                delete_response.text,
            )


def test_stock_manager_mutates_request_items_but_cannot_delete_request(
    client_factory, session, seed
):
    product = Product(
        category_id=seed["category"].id,
        currency_id=seed["currency"].id,
        unit_id=seed["unit"].id,
        name="Cola",
        barcode="COLA-1",
        photo="",
    )
    purchase_request = PurchaseRequest(
        warehouse_id=seed["warehouse_a"].id,
        request_no="PR-TEST-1",
        request_type="purchase",
        requested_by="Stock Manager",
        approved_by="",
        status="pending",
        reason="Restock",
        request_date=datetime.now(timezone.utc),
    )
    session.add_all([product, purchase_request])
    session.commit()
    session.refresh(product)
    session.refresh(purchase_request)

    with client_factory("Stock Manager") as client:
        created = client.post(
            "/purchase_request_items/",
            json={
                "stock_request_id": purchase_request.id,
                "product_id": product.id,
                "unit": "pc",
                "qty": 2,
            },
        )
        assert created.status_code == 200, created.text
        item_id = created.json()["id"]

        updated = client.put(
            f"/purchase_request_items/{item_id}",
            json={"qty": 5},
        )
        assert updated.status_code == 200, updated.text
        assert updated.json()["qty"] == 5

        deleted = client.delete(f"/purchase_request_items/{item_id}")
        assert deleted.status_code == 200, deleted.text

        request_delete = client.delete(
            f"/purchase_request/{purchase_request.id}"
        )
        assert request_delete.status_code == 403, request_delete.text

    with client_factory("Admin") as client:
        admin_delete = client.delete(
            f"/purchase_request/{purchase_request.id}"
        )
        assert admin_delete.status_code == 200, admin_delete.text


@pytest.mark.parametrize(
    "path",
    ["/sale/", "/purchase/", "/stock_adjustment/", "/product_transfer/"],
)
def test_supervisor_can_read_report_routers(client_factory, path):
    with client_factory("Supervisor") as client:
        assert client.get(path).status_code == 200
        assert client.post(path, json={}).status_code == 403


def test_cashier_can_read_product_but_not_write(client_factory):
    with client_factory("Cashier") as client:
        assert client.get("/product/").status_code == 200
        assert client.post("/product/", json={}).status_code == 403


@pytest.mark.parametrize(
    "role_name,report_ok,purchase_ok,sale_ok",
    [
        ("Admin", True, True, True),
        ("Supervisor", True, True, True),
        ("Stock Manager", False, True, False),
        ("Cashier", False, False, True),
    ],
)
def test_dashboard_and_home_default_role_matrix(
    client_factory, role_name, report_ok, purchase_ok, sale_ok
):
    with client_factory(role_name) as client:
        for path in (
            "/api/kpi-data",
            "/api/monthly-sales",
            "/api/revenue-by-category",
            "/api/low-stock-products",
            "/api/top-selling-products",
        ):
            assert (client.get(path).status_code == 403) is (not report_ok)
        assert (client.get("/api/recent-purchases").status_code == 403) is (
            not purchase_ok
        )
        assert (client.get("/api/recent-sales").status_code == 403) is (not sale_ok)
        assert client.get("/api/product-category/").status_code == 200
        assert client.put("/profile/me", json={}).status_code != 403


@pytest.mark.parametrize(
    "role_name,permissions,report_status,purchase_status,sale_status",
    [
        ("Custom Empty", {}, 403, 403, 403),
        ("Custom Report", {"report": "view"}, 200, 403, 403),
        ("Custom Purchase", {"purchase": "view"}, 403, 200, 403),
        ("Custom Sale", {"sale": "view"}, 403, 403, 200),
    ],
)
def test_custom_role_report_and_home_permissions(
    session,
    client_factory,
    role_name,
    permissions,
    report_status,
    purchase_status,
    sale_status,
):
    session.add(Role(name=role_name, permissions=permissions, is_active=True))
    session.commit()

    with client_factory(role_name) as client:
        assert client.get("/api/monthly-sales").status_code == report_status
        assert client.get("/api/recent-purchases").status_code == purchase_status
        assert client.get("/api/recent-sales").status_code == sale_status


def test_telegram_and_auth_gates(client_factory):
    with client_factory("Admin") as client:
        assert client.post("/telegram/send", json={}).status_code != 403
    for role_name in ("Supervisor", "Stock Manager", "Cashier"):
        with client_factory(role_name) as client:
            assert client.post("/telegram/send", json={}).status_code == 403
    with client_factory(None) as client:
        assert client.post("/auth/login/", json={}).status_code == 422


def test_telegram_stays_admin_role_only(client_factory):
    payload = {"title": "Test", "message": "Hello"}
    with client_factory("Admin") as client:
        response = client.post("/telegram/send", json=payload)
        assert response.status_code == 200, response.text

    with client_factory(
        "Config Editor", {"system_configuration": "full"}
    ) as client:
        response = client.post("/telegram/send", json=payload)
        assert response.status_code == 403, response.text

    with client_factory("Owner") as client:
        response = client.post("/telegram/send", json=payload)
        assert response.status_code == 403, response.text


def test_no_token_is_rejected(client_factory):
    with client_factory(None) as client:
        assert client.get("/product/").status_code in (401, 403)
        assert client.post("/product/", json={}).status_code in (401, 403)
        assert client.post("/stock_adjustment/", json={}).status_code in (401, 403)
        assert client.post("/telegram/send", json={}).status_code in (401, 403)
        assert client.put("/profile/me", json={}).status_code in (401, 403)
