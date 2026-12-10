from datetime import datetime, timedelta, timezone
from html import escape
import logging

from fastapi import BackgroundTasks, Depends
from requests import RequestException
from sqlalchemy import event, inspect
from sqlmodel import Session, select

from app.crud.system_configuration.system_configuration import get_low_stock_warning
from app.models.product import Product
from app.models.warehouse_stock import WarehouseStock
from app.security import get_current_user
from app.services import telegram_service
from database import get_session


logger = logging.getLogger(__name__)


def _send_alert(product_id: int, name: str, quantity: int, threshold: int):
    alert_time = datetime.now(timezone(timedelta(hours=7))).strftime(
        "%d/%m/%Y %H:%M"
    )
    message = (
        "🛒 <b>INVENTORY SYSTEM</b>\n"
        "━━━━━━━━━━━━━━━━\n\n"
        "⚠️ <b>LOW STOCK ALERT</b>\n\n"
        f"🏷 <b>Product:</b> {escape(name)}\n"
        f"🆔 <b>Product ID:</b> {product_id}\n\n"
        f"📦 <b>Stock remaining:</b> {quantity}\n"
        f"🔔 <b>Warning level:</b> {threshold}\n"
        "🏬 <b>Stock scope:</b> All warehouses\n\n"
        "Please restock this product.\n\n"
        f"📅 <b>Date:</b> {alert_time} (UTC+7)\n"
        "━━━━━━━━━━━━━━━━\n"
        "🤖 Sent by Inventory Bot"
    )
    try:
        telegram_service.send_message(message).raise_for_status()
    except RequestException:
        # Request exceptions can contain the bot token in the URL.
        logger.warning("Telegram low-stock alert failed for product %s", product_id)


def _stock_totals(session, product_ids):
    # A locking read uses the latest quantities even under MySQL REPEATABLE READ.
    rows = session.exec(
        select(WarehouseStock.product_id, WarehouseStock.qty)
        .where(WarehouseStock.product_id.in_(product_ids))
        .order_by(WarehouseStock.product_id, WarehouseStock.id)
        .with_for_update()
    )
    totals = {}
    for product_id, qty in rows:
        totals[product_id] = totals.get(product_id, 0) + qty
    return totals


def enable_low_stock_alerts(
    background_tasks: BackgroundTasks,
    session: Session = Depends(get_session),
    user=Depends(get_current_user),
):
    if not telegram_service.BOT_TOKEN or not telegram_service.CHAT_ID:
        return

    configuration_id = user.system_configuration_id
    initial = {}
    alerts = []

    @event.listens_for(session, "before_flush")
    def capture_initial_stock(session, flush_context, instances):
        product_ids = set()
        for row in session.new | session.dirty | session.deleted:
            if isinstance(row, WarehouseStock):
                product_ids.add(row.product_id)
                product_ids.update(inspect(row).attrs.product_id.history.deleted)
        unseen = product_ids - initial.keys()
        if unseen:
            totals = _stock_totals(session, unseen)
            initial.update((key, totals.get(key)) for key in unseen)

    @event.listens_for(session, "before_commit")
    def collect_alerts(session):
        session.flush()
        if not initial:
            return
        threshold = get_low_stock_warning(session, configuration_id)
        for product_id, qty in _stock_totals(session, initial).items():
            previous = initial[product_id]
            if qty <= threshold and (previous is None or previous > threshold):
                product = session.get(Product, product_id)
                alerts.append((product_id, product.name, qty, threshold))

    @event.listens_for(session, "after_commit")
    def queue_alerts(session):
        for alert in alerts:
            background_tasks.add_task(_send_alert, *alert)
        clear_pending(session)

    @event.listens_for(session, "after_rollback")
    def clear_pending(session):
        initial.clear()
        alerts.clear()
