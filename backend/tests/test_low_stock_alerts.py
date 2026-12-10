import asyncio

import pytest
from fastapi import BackgroundTasks
from fastapi.testclient import TestClient
from requests import Response, Timeout
from sqlmodel import Session, select

from app.models.system_configuration import SystemConfiguration
from app.models.warehouse_stock import WarehouseStock
from app.security import get_current_user
from app.services import telegram_service
from app.services.low_stock_alerts import enable_low_stock_alerts
from database import get_session
from main import app
from test_stock_flows import make_customer, make_stocked_product, make_user, sale_payload


@pytest.mark.parametrize("chat_id, expected", [("test-chat", 1), ("", 0)])
def test_initial_low_stock_requires_telegram_configuration(session, seed, monkeypatch, chat_id, expected):
    user = make_user(session, seed)
    tasks = BackgroundTasks()
    monkeypatch.setattr(telegram_service, "BOT_TOKEN", "test-token")
    monkeypatch.setattr(telegram_service, "CHAT_ID", chat_id)
    enable_low_stock_alerts(tasks, session, user)
    make_stocked_product(session, seed, 0)
    assert len(tasks.tasks) == expected


def test_checkout_alerts_only_on_crossing_across_warehouses(session, seed, monkeypatch):
    user = make_user(session, seed)
    config = session.get(SystemConfiguration, user.system_configuration_id)
    config.low_stock_warning = 5
    customer = make_customer(session)
    product = make_stocked_product(session, seed, 8, name="Tea & <Mint>")
    session.add(WarehouseStock(product_id=product.id, warehouse_id=seed["warehouse_b"].id, qty=2))
    session.commit()
    sent = []

    def fake_post(url, *, json, timeout):
        sent.append(json)
        response = Response()
        response.status_code = 200
        return response

    def request_session():
        with Session(session.get_bind()) as request_db:
            yield request_db

    monkeypatch.setattr(telegram_service, "BOT_TOKEN", "test-token")
    monkeypatch.setattr(telegram_service, "CHAT_ID", "test-chat")
    monkeypatch.setattr(telegram_service.requests, "post", fake_post)
    monkeypatch.setitem(app.dependency_overrides, get_current_user, lambda: user)
    monkeypatch.setitem(app.dependency_overrides, get_session, request_session)

    with TestClient(app) as client:
        for qty, count in [(3, 0), (2, 1), (1, 1)]:
            payload = sale_payload(user.id, customer.id, product.id, qty).model_dump(mode="json")
            payload["reference_no"] = f"PAY-{qty}"
            response = client.post("/sale/checkout/", json=payload)
            assert response.status_code == 200, response.text
            assert len(sent) == count

    assert sent[0]["chat_id"] == "test-chat"
    assert "Tea &amp; &lt;Mint&gt;" in sent[0]["text"]
    assert "<b>Stock remaining:</b> 5" in sent[0]["text"]
    assert "<b>Warning level:</b> 5" in sent[0]["text"]


def test_alert_uses_committed_total_and_rearms_after_restock(session, seed, monkeypatch, caplog):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 60)
    stock = session.exec(select(WarehouseStock).where(WarehouseStock.product_id == product.id)).one()
    tasks = BackgroundTasks()
    monkeypatch.setattr(telegram_service, "BOT_TOKEN", "test-token")
    monkeypatch.setattr(telegram_service, "CHAT_ID", "test-chat")
    enable_low_stock_alerts(tasks, session, user)

    stock.qty = 40
    session.flush()
    session.rollback()
    assert tasks.tasks == []

    stock.qty = 40
    session.flush()
    session.add(WarehouseStock(product_id=product.id, warehouse_id=seed["warehouse_b"].id, qty=20))
    session.commit()
    assert tasks.tasks == []  # Moving stock between warehouses preserves the total.

    for qty, count in [(30, 1), (25, 1), (40, 1), (29, 2)]:
        stock.qty = qty
        session.commit()
        assert len(tasks.tasks) == count

    def timeout(message):
        raise Timeout("private-credential")

    monkeypatch.setattr(telegram_service, "send_message", timeout)
    asyncio.run(tasks())
    assert session.get(WarehouseStock, stock.id).qty == 29
    assert "Telegram low-stock alert failed" in caplog.text
    assert "private-credential" not in caplog.text
