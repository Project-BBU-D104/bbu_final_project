from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlmodel import Session, select

from app.models.role import Role
from app.models.stock_adjustment import StockAdjustment
from app.models.user import User
from app.routes.purchase import purchase as purchase_routes
from app.routes.stock import stock_adjustment as adjustment_routes
from app.security import get_current_user
from database import get_session
from test_stock_flows import make_stocked_product, make_user, stock_qty


def _make_role_user(session, role_name, email):
    role = session.exec(select(Role).where(Role.name == role_name)).first()
    if role is None:
        role = Role(name=role_name)
        session.add(role)
        session.commit()
        session.refresh(role)
    user = User(
        name=role_name, email=email, password="x", role_id=role.id,
        phone=None, photo=None, is_active=True,
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    return user


def _client(session, monkeypatch, user=None):
    app = FastAPI()
    app.include_router(adjustment_routes.router)
    app.include_router(purchase_routes.router)
    app.dependency_overrides[get_session] = lambda: session
    if user is not None:
        app.dependency_overrides[get_current_user] = lambda: user

    async def noop(*args, **kwargs):
        pass

    monkeypatch.setattr(adjustment_routes.FastAPICache, "clear", noop)
    monkeypatch.setattr(adjustment_routes, "clear_stock_caches", noop)
    monkeypatch.setattr(purchase_routes.FastAPICache, "clear", noop)
    monkeypatch.setattr(purchase_routes, "clear_stock_caches", noop)
    return TestClient(app)


def _payload(user_id, product_id, warehouse_id, **overrides):
    return {
        "user_id": user_id,
        "product_id": product_id,
        "warehouse_id": warehouse_id,
        "adjustment_type": "increase",
        "source_type": "count_correction",
        "qty": 2,
        "reason": "Stocktake",
        "reference_no": "",
        **overrides,
    }


def test_adjustment_create_rejects_other_user(session, seed, monkeypatch):
    user = _make_role_user(session, "Stock Manager", "stockmanager@example.com")
    product = make_stocked_product(session, seed, qty=10)
    a = seed["warehouse_a"].id
    with _client(session, monkeypatch, user) as client:
        response = client.post(
            "/stock_adjustment/",
            json=_payload(user.id + 1, product.id, a),
        )
    assert response.status_code == 403
    assert stock_qty(session, product.id, a) == 10


def test_adjustment_update_cannot_reassign_user(session, seed, monkeypatch):
    user = _make_role_user(session, "Stock Manager", "stockmanager@example.com")
    other = make_user(session)
    product = make_stocked_product(session, seed, qty=10)
    a = seed["warehouse_a"].id
    with _client(session, monkeypatch, user) as client:
        created = client.post(
            "/stock_adjustment/",
            json=_payload(user.id, product.id, a),
        )
        assert created.status_code == 200, created.text
        adjustment_id = created.json()["id"]
        updated = client.put(
            f"/stock_adjustment/{adjustment_id}",
            json={"user_id": other.id, "reason": "Recount", "source_type": "count_correction"},
        )
        assert updated.status_code == 200, updated.text
        assert updated.json()["source_type"] == "count_correction"

    session.expire_all()
    saved = session.exec(select(StockAdjustment).where(StockAdjustment.id == adjustment_id)).one()
    assert saved.user_id == user.id
    assert saved.reason == "Recount"


def test_adjustment_roles_are_admin_and_stock_manager_only(session, seed, monkeypatch):
    cashier = make_user(session)
    product = make_stocked_product(session, seed, qty=10)
    a = seed["warehouse_a"].id
    with _client(session, monkeypatch, cashier) as client:
        response = client.post(
            "/stock_adjustment/",
            json=_payload(cashier.id, product.id, a),
        )
        assert response.status_code == 403
        assert client.get("/stock_adjustment/").status_code == 403
    assert stock_qty(session, product.id, a) == 10

    admin = _make_role_user(session, "Admin", "admin@example.com")
    with _client(session, monkeypatch, admin) as client:
        response = client.post(
            "/stock_adjustment/",
            json=_payload(admin.id, product.id, a),
        )
        assert response.status_code == 200, response.text
    assert stock_qty(session, product.id, a) == 12


def test_adjustment_and_purchase_mutations_require_sign_in(session, seed, monkeypatch):
    with _client(session, monkeypatch) as client:
        assert client.put("/stock_adjustment/1", json={"reason": "x"}).status_code in (401, 403)
        assert client.delete("/stock_adjustment/1").status_code in (401, 403)
        assert client.put("/purchase/1", json={"reason": "x"}).status_code in (401, 403)
        assert client.delete("/purchase/1").status_code in (401, 403)
