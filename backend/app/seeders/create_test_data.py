# python -m app.seeders.create_test_data
"""
Seed data good enough to exercise every screen.

Run after create_default_data (units, currencies, warehouses, configuration)
and create_admin_user (roles, users):

    python -m app.seeders.create_test_data

Idempotent: every row is looked up by a natural key (name, barcode,
invoice_no, reference_no) before it is inserted.
"""

import json
from datetime import datetime, timedelta, timezone
from decimal import Decimal
from typing import Optional

from sqlmodel import Session, select

from database import engine
from app.models import (
    AuditLogs,
    Category,
    Currency,
    Customer,
    PaymentType,
    Product,
    ProductTransfer,
    ProductTransferItem,
    Purchase,
    PurchaseItem,
    PurchasePayment,
    PurchaseRequest,
    PurchaseRequestItems,
    Sale,
    SaleItems,
    SalePayment,
    StockAdjustment,
    Supplier,
    Unit,
    User,
    Warehouse,
    WarehouseStock,
)


BASE_STOCK = 120

CATEGORIES = {
    "Beverages": "Soft drinks, water, beer and energy drinks",
    "Snacks": "Chips, biscuits and instant food",
    "Personal Care": "Toothpaste, shampoo and soap",
    "Stationery": "Office and school supplies",
    "Household": "Cleaning products and paper goods",
    "Dairy & Bakery": "Milk, yogurt, bread and eggs",
}

SUPPLIERS = [
    ("Angkor Beverage Co.", "012 111 222", "sales@angkorbev.example", "Phnom Penh", "St. 271, Tuol Kork"),
    ("Mekong Snack Distributor", "012 333 444", "order@mekongsnack.example", "Phnom Penh", "St. 60, Sen Sok"),
    ("Sokimex Trading", "012 555 666", "info@sokimextrade.example", "Phnom Penh", "Monivong Blvd"),
    ("Khmer Stationery Supply", "012 777 888", "hello@khmersupply.example", "Phnom Penh", "St. 143, Toul Tom Pong"),
    ("Cambodia Daily Foods", "012 999 000", "orders@cambodiafoods.example", "Phnom Penh", "St. 217, Olympic"),
    ("Golden House Trading", "012 222 333", "sales@goldenhouse.example", "Phnom Penh", "St. 105, Toul Kork"),
    ("Bayon Import Export", "012 444 555", "contact@bayonimport.example", "Sihanoukville", "National Road 4"),
]

CUSTOMERS = [
    ("Sok Dara", "098 111 222", "Phnom Penh"),
    ("Chan Sreyneang", "098 333 444", "Siem Reap"),
    ("Vong Vibol", "098 555 666", "Battambang"),
    ("Ly Sothea", "098 777 888", "Kampong Cham"),
    ("Sunrise Mini Mart", "098 999 000", "Phnom Penh"),
    ("Riverside Café", "098 222 333", "Phnom Penh"),
    ("Heng Sokha", "098 444 555", "Kandal"),
    ("Nget Bopha", "098 666 777", "Takeo"),
    ("Kandal General Store", "098 888 999", "Kandal"),
    ("Touch Kimhong", "098 121 314", "Prey Veng"),
]

# (name, barcode, category, unit, cost price, sale price)
PRODUCTS = [
    ("Coca-Cola 330ml", "884000001001", "Beverages", "Can", "0.35", "0.60"),
    ("Angkor Beer 330ml", "884000001002", "Beverages", "Can", "0.40", "0.70"),
    ("Sting Energy 330ml", "884000001003", "Beverages", "Bottle", "0.38", "0.65"),
    ("Water 1.5L", "884000001004", "Beverages", "Bottle", "0.25", "0.45"),
    ("Milo 300g", "884000001005", "Beverages", "Pack", "2.10", "3.20"),
    ("Lays Chips 60g", "884000001006", "Snacks", "Pack", "0.80", "1.20"),
    ("Oreo 133g", "884000001007", "Snacks", "Pack", "0.95", "1.40"),
    ("Instant Noodles", "884000001008", "Snacks", "Pack", "0.30", "0.50"),
    ("Toothpaste 100g", "884000001009", "Personal Care", "Piece", "1.10", "1.80"),
    ("Shampoo 400ml", "884000001010", "Personal Care", "Bottle", "2.50", "3.90"),
    ("Soap 100g", "884000001011", "Personal Care", "Piece", "0.45", "0.80"),
    ("A4 Paper Ream", "884000001012", "Stationery", "Pack", "3.40", "4.80"),
    ("Pepsi 330ml", "884000001013", "Beverages", "Can", "0.33", "0.60"),
    ("Fanta Orange 330ml", "884000001014", "Beverages", "Can", "0.33", "0.60"),
    ("Iced Coffee 240ml", "884000001015", "Beverages", "Can", "0.45", "0.80"),
    ("Choco Pie 12pcs", "884000001016", "Snacks", "Box", "1.80", "2.60"),
    ("Fish Snack 20g", "884000001017", "Snacks", "Pack", "0.25", "0.50"),
    ("Rice Crackers 100g", "884000001018", "Snacks", "Pack", "0.70", "1.10"),
    ("Face Wash 100ml", "884000001019", "Personal Care", "Bottle", "1.60", "2.50"),
    ("Conditioner 400ml", "884000001020", "Personal Care", "Bottle", "2.60", "4.00"),
    ("Ballpoint Pens Box", "884000001021", "Stationery", "Box", "1.50", "2.40"),
    ("Notebook A5", "884000001022", "Stationery", "Piece", "0.55", "0.95"),
    ("Sticky Notes", "884000001023", "Stationery", "Pack", "0.60", "1.00"),
    ("Dish Soap 500ml", "884000001024", "Household", "Bottle", "0.90", "1.50"),
    ("Laundry Detergent 1kg", "884000001025", "Household", "Pack", "1.80", "2.80"),
    ("Tissue Box", "884000001026", "Household", "Box", "0.65", "1.10"),
    ("Trash Bags 20pcs", "884000001027", "Household", "Pack", "0.55", "0.95"),
    ("Fresh Milk 1L", "884000001028", "Dairy & Bakery", "Bottle", "1.30", "2.00"),
    ("Yogurt Drink 180ml", "884000001029", "Dairy & Bakery", "Bottle", "0.40", "0.70"),
    ("Sandwich Bread", "884000001030", "Dairy & Bakery", "Pack", "0.90", "1.50"),
    ("Eggs 30pcs", "884000001031", "Dairy & Bakery", "Box", "2.80", "4.00"),
]

# invoice, supplier, warehouse reference, days ago, paid ratio, items [(product, qty, cost)], payment type
PURCHASES = [
    ("PUR-2026-001", "Angkor Beverage Co.", "WH001", 40, "1",
     [("Coca-Cola 330ml", 300, "0.35"), ("Sting Energy 330ml", 240, "0.38")], "ABA Bank"),
    ("PUR-2026-002", "Mekong Snack Distributor", "WH001", 28, "0.5",
     [("Lays Chips 60g", 200, "0.80"), ("Oreo 133g", 160, "0.95"), ("Instant Noodles", 400, "0.30")], "Cash"),
    ("PUR-2026-003", "Khmer Stationery Supply", "WH002", 18, "1",
     [("A4 Paper Ream", 120, "3.40"), ("Toothpaste 100g", 90, "1.10")], "Bank Transfer"),
    ("PUR-2026-004", "Cambodia Daily Foods", "WH001", 25, "1",
     [("Fresh Milk 1L", 120, "1.30"), ("Yogurt Drink 180ml", 200, "0.40"), ("Eggs 30pcs", 60, "2.80")], "Cash"),
    ("PUR-2026-005", "Golden House Trading", "WH002", 20, "0.5",
     [("Dish Soap 500ml", 150, "0.90"), ("Laundry Detergent 1kg", 100, "1.80"), ("Tissue Box", 200, "0.65")], "ABA Bank"),
    ("PUR-2026-006", "Angkor Beverage Co.", "WH001", 15, "1",
     [("Pepsi 330ml", 240, "0.33"), ("Fanta Orange 330ml", 240, "0.33"), ("Iced Coffee 240ml", 120, "0.45")], "Cash"),
    ("PUR-2026-007", "Bayon Import Export", "WH001", 10, "0",
     [("Choco Pie 12pcs", 80, "1.80"), ("Fish Snack 20g", 300, "0.25"), ("Notebook A5", 100, "0.55")], "Wing"),
    ("PUR-2026-008", "Mekong Snack Distributor", "WH002", 4, "1",
     [("Rice Crackers 100g", 150, "0.70"), ("Sandwich Bread", 80, "0.90"), ("Sticky Notes", 100, "0.60")], "Cash"),
]

# invoice, customer, days ago, paid ratio, items [(product, qty, price)], payment method
SALES = [
    ("INV-2026-001", "Sok Dara", 14, "1",
     [("Coca-Cola 330ml", 6, "0.60"), ("Lays Chips 60g", 2, "1.20")], "Cash"),
    ("INV-2026-002", "Chan Sreyneang", 12, "0.4",
     [("Angkor Beer 330ml", 12, "0.70"), ("Water 1.5L", 4, "0.45")], "Cash"),
    ("INV-2026-003", "Vong Vibol", 9, "1",
     [("Milo 300g", 2, "3.20"), ("Oreo 133g", 3, "1.40"), ("Sting Energy 330ml", 6, "0.65")], "ABA Bank"),
    ("INV-2026-004", "Ly Sothea", 5, "0",
     [("A4 Paper Ream", 2, "4.80")], "Cash"),
    ("INV-2026-005", "Sok Dara", 2, "1",
     [("Shampoo 400ml", 1, "3.90"), ("Soap 100g", 3, "0.80")], "Wing"),
    ("INV-2026-006", "Sunrise Mini Mart", 20, "1",
     [("Pepsi 330ml", 24, "0.60"), ("Fanta Orange 330ml", 12, "0.60")], "ABA Bank"),
    ("INV-2026-007", "Sok Dara", 18, "1",
     [("Fresh Milk 1L", 6, "2.00"), ("Sandwich Bread", 2, "1.50"), ("Eggs 30pcs", 1, "4.00")], "Cash"),
    ("INV-2026-008", "Riverside Café", 16, "0.5",
     [("Iced Coffee 240ml", 24, "0.80"), ("Milo 300g", 4, "3.20")], "ABA Bank"),
    ("INV-2026-009", "Heng Sokha", 13, "1",
     [("Laundry Detergent 1kg", 2, "2.80"), ("Dish Soap 500ml", 3, "1.50"), ("Soap 100g", 2, "0.80")], "Cash"),
    ("INV-2026-010", "Chan Sreyneang", 11, "1",
     [("Choco Pie 12pcs", 2, "2.60"), ("Fish Snack 20g", 6, "0.50"), ("Yogurt Drink 180ml", 6, "0.70")], "Wing"),
    ("INV-2026-011", "Kandal General Store", 8, "0.6",
     [("Instant Noodles", 40, "0.50"), ("Water 1.5L", 12, "0.45"), ("Lays Chips 60g", 10, "1.20")], "ABA Bank"),
    ("INV-2026-012", "Nget Bopha", 6, "1",
     [("Shampoo 400ml", 1, "3.90"), ("Conditioner 400ml", 1, "4.00"), ("Face Wash 100ml", 1, "2.50")], "Cash"),
    ("INV-2026-013", "Touch Kimhong", 4, "0",
     [("Notebook A5", 5, "0.95"), ("Ballpoint Pens Box", 2, "2.40"), ("Sticky Notes", 3, "1.00")], "Cash"),
    ("INV-2026-014", "Ly Sothea", 3, "1",
     [("Angkor Beer 330ml", 24, "0.70"), ("Sting Energy 330ml", 12, "0.65"), ("Fish Snack 20g", 4, "0.50")], "Wing"),
    ("INV-2026-015", "Sunrise Mini Mart", 1, "1",
     [("Coca-Cola 330ml", 48, "0.60"), ("Pepsi 330ml", 24, "0.60"), ("Oreo 133g", 12, "1.40"), ("Tissue Box", 6, "1.10")], "ABA Bank"),
]

# reference, from warehouse, to warehouse, days ago, items [(product, qty)]
TRANSFERS = [
    ("TRF-2026-001", "WH001", "WH002", 6,
     [("Coca-Cola 330ml", 40), ("Instant Noodles", 60)]),
    ("TRF-2026-002", "WH001", "WH002", 3,
     [("Fresh Milk 1L", 40), ("Eggs 30pcs", 20)]),
    ("TRF-2026-003", "WH002", "WH001", 1,
     [("A4 Paper Ream", 30), ("Dish Soap 500ml", 40)]),
]

# reference, warehouse, product, kind, source, qty, days ago, reason
ADJUSTMENTS = [
    ("ADJ-2026-001", "WH001", "Water 1.5L", "increase", "count_correction", 12, 10, "Stock count correction"),
    ("ADJ-2026-002", "WH001", "Lays Chips 60g", "decrease", "damage", 5, 4, "Damaged packaging"),
    ("ADJ-2026-003", "WH002", "A4 Paper Ream", "increase", "count_correction", 8, 1, "Stock count correction"),
    ("ADJ-2026-004", "WH002", "Sandwich Bread", "decrease", "expiry", 6, 2, "Expired stock"),
    ("ADJ-2026-005", "WH001", "Fanta Orange 330ml", "decrease", "damage", 4, 7, "Damaged goods"),
    ("ADJ-2026-006", "WH002", "Tissue Box", "increase", "count_correction", 10, 3, "Stock count correction"),
]

# request_no, warehouse, days ago, status, items [(product, unit, qty)], reason
PURCHASE_REQUESTS = [
    ("REQ-2026-001", "WH001", 8, "Approved",
     [("Milo 300g", "Pack", 24), ("Soap 100g", "Piece", 48)], "Low stock"),
    ("REQ-2026-002", "WH002", 2, "Pending",
     [("A4 Paper Ream", "Pack", 20)], "Low stock"),
    ("REQ-2026-003", "WH001", 5, "Rejected",
     [("Pepsi 330ml", "Can", 120), ("Fanta Orange 330ml", "Can", 120)], "Overstock"),
    ("REQ-2026-004", "WH002", 1, "Pending",
     [("Dish Soap 500ml", "Bottle", 60), ("Trash Bags 20pcs", "Pack", 100)], "Low stock"),
    ("REQ-2026-005", "WH001", 12, "Approved",
     [("Water 1.5L", "Bottle", 200), ("Instant Noodles", "Pack", 300)], "Weekly restock"),
]


def _money(value) -> Decimal:
    return Decimal(str(value)).quantize(Decimal("0.01"))


def _ensure(session: Session, model, lookup: dict, values: Optional[dict] = None):
    """Return the row matching `lookup`, creating it from `lookup + values` if absent."""
    row = session.exec(select(model).filter_by(**lookup)).first()
    if row is not None:
        return row
    row = model(**lookup, **(values or {}))
    session.add(row)
    session.commit()
    session.refresh(row)
    return row


def _payment_status(total: Decimal, paid: Decimal) -> str:
    if paid <= 0:
        return "Unpaid"
    if paid < total:
        return "Partial"
    return "Paid"


def compute_stock_qty(base_qty: int, movements: list[int]) -> int:
    """On-hand quantity for one product in one warehouse.

    `movements` are signed: positive means stock in, negative means stock
    out. The result is clamped at zero — the app forbids negative stock.
    """
    return max(0, base_qty + sum(movements))


def _seed_master(session: Session) -> dict:
    currencies = {
        row.code: row for row in session.exec(select(Currency)).all()
    }
    units = {row.name: row for row in session.exec(select(Unit)).all()}
    payment_types = {
        row.name: row for row in session.exec(select(PaymentType)).all()
    }
    warehouse = _ensure(
        session,
        Warehouse,
        {"reference_no": "WH001"},
        {"name": "ទីទីម៉ាត ផ្លូវ 60", "location": "St. 60, Sen Sok", "note": "Main warehouse"},
    )
    warehouse_2 = _ensure(
        session,
        Warehouse,
        {"reference_no": "WH002"},
        {"name": "ទីទីម៉ាត ផ្សារថ្មី", "location": "St. 271, Toul Kork", "note": "Second warehouse"},
    )

    categories = {
        name: _ensure(session, Category, {"name": name}, {"description": description})
        for name, description in CATEGORIES.items()
    }
    suppliers = {
        name: _ensure(
            session,
            Supplier,
            {"name": name},
            {"phone": phone, "email": email, "map": map_url, "address": address, "status": True},
        )
        for name, phone, email, address, map_url in SUPPLIERS
    }
    customers = {
        name: _ensure(
            session,
            Customer,
            {"name": name},
            {"phone": phone, "address": address, "is_active": True},
        )
        for name, phone, address in CUSTOMERS
    }

    products = {
        name: _ensure(
            session,
            Product,
            {"barcode": barcode},
            {
                "name": name,
                "category_id": categories[category].id,
                "currency_id": currencies["USD"].id,
                "unit_id": units[unit].id,
                "photo": "",
                "cost_price": _money(cost),
                "sale_price": _money(price),
            },
        )
        for name, barcode, category, unit, cost, price in PRODUCTS
    }

    return {
        "warehouses": [warehouse, warehouse_2],
        "currency": currencies["USD"],
        "payment_types": payment_types,
        "suppliers": suppliers,
        "customers": customers,
        "products": products,
    }


def _seed_purchases(session, data, movements):
    users = {u.name: u for u in session.exec(select(User)).all()}
    for invoice_no, supplier, wh_ref, days_ago, paid_ratio, items, pay_type in PURCHASES:
        purchase = _ensure(
            session,
            Purchase,
            {"invoice_no": invoice_no},
            {
                "user_id": users["admin"].id,
                "supplier_id": data["suppliers"][supplier].id,
                "warehouse_id": _warehouse(data, wh_ref).id,
                "purchase_date": _days_ago(days_ago),
                "subtotal": _money(0),
                "tax_amount": _money(0),
                "discount_amount": _money(0),
                "total_amount": _money(0),
                "paid_amount": _money(0),
                "due_amount": _money(0),
                "payment_status": "Unpaid",
                "status": "Completed",
                "currency_id": data["currency"].id,
                "currency_code": data["currency"].code,
                "currency_symbol": data["currency"].symbol,
            },
        )
        if _has_items(session, PurchaseItem, purchase.id):
            continue

        subtotal = Decimal("0.00")
        for product_name, qty, cost in items:
            product = data["products"][product_name]
            line = _money(Decimal(cost) * qty)
            subtotal += line
            session.add(PurchaseItem(
                purchase_id=purchase.id,
                product_id=product.id,
                cost_price=_money(cost),
                qty=_money(qty),
                subtotal=line,
            ))
            movements.setdefault((product.id, purchase.warehouse_id), []).append(qty)

        paid = _money(subtotal * Decimal(paid_ratio))
        purchase.subtotal = subtotal
        purchase.total_amount = subtotal
        purchase.paid_amount = paid
        purchase.initial_paid_amount = paid
        purchase.due_amount = subtotal - paid
        purchase.payment_status = _payment_status(subtotal, paid)
        session.add(purchase)
        if paid > 0:
            session.add(PurchasePayment(
                supplier_id=purchase.supplier_id,
                purchase_id=purchase.id,
                payment_type_id=data["payment_types"][pay_type].id,
                currency_id=data["currency"].id,
                payment_no=f"PP-{invoice_no}",
                amount=float(paid),
                purchase_currency_amount=paid,
                payment_date=_days_ago(days_ago),
                note="",
                status="Completed",
            ))
        session.commit()


def _seed_sales(session, data, movements):
    users = {u.name: u for u in session.exec(select(User)).all()}
    default_warehouse = data["warehouses"][0]
    for invoice_no, customer, days_ago, paid_ratio, items, pay_method in SALES:
        sale = _ensure(
            session,
            Sale,
            {"invoice_no": invoice_no},
            {
                "user_id": users["cashier"].id,
                "customer_id": data["customers"][customer].id,
                "sale_date": _days_ago(days_ago),
                "subtotal": _money(0),
                "tax_amount": _money(0),
                "discount_amount": _money(0),
                "total_amount": _money(0),
                "paid_amount": _money(0),
                "due_amount": _money(0),
                "payment_status": "Unpaid",
                "status": "Completed",
                "payment_method": pay_method,
                "warehouse_id": default_warehouse.id,
                "currency_code": data["currency"].code,
                "currency_symbol": data["currency"].symbol,
            },
        )
        if _has_items(session, SaleItems, sale.id, "sale_id"):
            continue

        subtotal = Decimal("0.00")
        for product_name, qty, price in items:
            product = data["products"][product_name]
            line = _money(Decimal(price) * qty)
            subtotal += line
            session.add(SaleItems(
                sale_id=sale.id,
                product_id=product.id,
                qty=qty,
                sale_price=_money(price),
                subtotal=line,
            ))
            # Sales check out from the configured default warehouse (WH001).
            movements.setdefault((product.id, default_warehouse.id), []).append(-qty)

        paid = _money(subtotal * Decimal(paid_ratio))
        sale.subtotal = subtotal
        sale.total_amount = subtotal
        sale.paid_amount = paid
        sale.due_amount = subtotal - paid
        sale.payment_status = _payment_status(subtotal, paid)
        session.add(sale)
        if paid > 0:
            session.add(SalePayment(
                user_id=sale.user_id,
                sale_id=sale.id,
                amount=paid,
                payment_method=pay_method,
                reference_no=f"SP-{invoice_no}",
                payment_date=_days_ago(days_ago),
                note="",
            ))
        session.commit()


def _seed_transfers(session, data, movements):
    for reference_no, from_ref, to_ref, days_ago, items in TRANSFERS:
        transfer = _ensure(
            session,
            ProductTransfer,
            {"reference_no": reference_no},
            {
                "from_warehouse_id": _warehouse(data, from_ref).id,
                "to_warehouse_id": _warehouse(data, to_ref).id,
                "transfer_date": _days_ago(days_ago),
            },
        )
        if _has_items(session, ProductTransferItem, transfer.id, "product_transfer_id"):
            continue
        for product_name, qty in items:
            product = data["products"][product_name]
            session.add(ProductTransferItem(
                product_id=product.id,
                product_transfer_id=transfer.id,
                qty=qty,
            ))
            movements.setdefault((product.id, transfer.from_warehouse_id), []).append(-qty)
            movements.setdefault((product.id, transfer.to_warehouse_id), []).append(qty)
        session.commit()


def _seed_adjustments(session, data, movements):
    users = {u.name: u for u in session.exec(select(User)).all()}
    for reference_no, wh_ref, product_name, kind, source_type, qty, days_ago, reason in ADJUSTMENTS:
        product_id = data["products"][product_name].id
        warehouse_id = _warehouse(data, wh_ref).id
        sign = qty if kind == "increase" else -qty
        previous = compute_stock_qty(BASE_STOCK, movements.get((product_id, warehouse_id), []))
        adjustment = _ensure(
            session,
            StockAdjustment,
            {"reference_no": reference_no},
            {
                "product_id": product_id,
                "warehouse_id": warehouse_id,
                "user_id": users["stockmanager"].id,
                "adjustment_type": kind,
                "source_type": source_type,
                "qty": qty,
                "previous_qty": previous,
                "new_qty": max(0, previous + sign),
                "reason": reason,
            },
        )
        movements.setdefault((adjustment.product_id, adjustment.warehouse_id), []).append(sign)
    session.commit()


def _seed_purchase_requests(session, data):
    users = {u.name: u for u in session.exec(select(User)).all()}
    for request_no, wh_ref, days_ago, status, items, reason in PURCHASE_REQUESTS:
        request = _ensure(
            session,
            PurchaseRequest,
            {"request_no": request_no},
            {
                "warehouse_id": _warehouse(data, wh_ref).id,
                "request_type": "Restock",
                "requested_by": users["stockmanager"].name,
                "approved_by": users["admin"].name if status == "Approved" else "",
                "status": status,
                "reason": reason,
                "request_date": _days_ago(days_ago),
                "approved_date": _days_ago(max(days_ago - 1, 0)) if status == "Approved" else None,
            },
        )
        if _has_items(session, PurchaseRequestItems, request.id, "purchase_request_id"):
            continue
        for product_name, unit, qty in items:
            session.add(PurchaseRequestItems(
                purchase_request_id=request.id,
                product_id=data["products"][product_name].id,
                unit=unit,
                qty=qty,
            ))
        session.commit()


def _seed_audit_logs(session, data):
    """Audit trail tied to the seeded records, so the audit screen has history."""
    users = {u.name: u for u in session.exec(select(User)).all()}

    def log(user, title, action, table, record_id, days_ago, old=None, new=None):
        _ensure(
            session,
            AuditLogs,
            {"title": title, "action": action, "table_name": table, "record_id": record_id},
            {
                "user_id": users[user].id,
                "old_value": json.dumps(old) if old else "",
                "new_value": json.dumps(new) if new else "",
                "created_at": _days_ago(days_ago),
                "updated_at": _days_ago(days_ago),
            },
        )

    purchase = session.exec(select(Purchase).where(Purchase.invoice_no == "PUR-2026-001")).first()
    sale = session.exec(select(Sale).where(Sale.invoice_no == "INV-2026-001")).first()
    adjustment = session.exec(select(StockAdjustment).where(StockAdjustment.reference_no == "ADJ-2026-001")).first()
    request = session.exec(select(PurchaseRequest).where(PurchaseRequest.request_no == "REQ-2026-001")).first()
    transfer = session.exec(select(ProductTransfer).where(ProductTransfer.reference_no == "TRF-2026-001")).first()
    customer = data["customers"]["Sunrise Mini Mart"]
    supplier = data["suppliers"]["Angkor Beverage Co."]
    cola = data["products"]["Coca-Cola 330ml"]
    milk = data["products"]["Fresh Milk 1L"]

    log("admin", "Signed in", "LOGIN", "user", users["admin"].id, 40)
    log("admin", f"Created purchase {purchase.invoice_no}", "CREATE", "purchases", purchase.id, 40,
        new={"invoice_no": purchase.invoice_no, "total_amount": str(purchase.total_amount),
             "payment_status": purchase.payment_status})
    log("admin", f"Created product {milk.name}", "CREATE", "product", milk.id, 26,
        new={"name": milk.name, "barcode": milk.barcode, "sale_price": str(milk.sale_price)})
    log("admin", f"Updated supplier {supplier.name}", "UPDATE", "supplier", supplier.id, 22,
        old={"phone": "012 111 221"}, new={"phone": supplier.phone})
    log("cashier", "Signed in", "LOGIN", "user", users["cashier"].id, 14)
    log("cashier", f"Created sale {sale.invoice_no}", "CREATE", "sales", sale.id, 14,
        new={"invoice_no": sale.invoice_no, "total_amount": str(sale.total_amount),
             "payment_status": sale.payment_status})
    log("cashier", "Signed out", "LOGOUT", "user", users["cashier"].id, 14)
    log("admin", f"Created customer {customer.name}", "CREATE", "customers", customer.id, 16,
        new={"name": customer.name, "phone": customer.phone, "address": customer.address})
    log("stockmanager", "Signed in", "LOGIN", "user", users["stockmanager"].id, 10)
    log("stockmanager", f"Stock adjustment {adjustment.reference_no}", "CREATE", "stock_adjustments", adjustment.id, 10,
        new={"reference_no": adjustment.reference_no, "adjustment_type": adjustment.adjustment_type,
             "source_type": adjustment.source_type, "qty": adjustment.qty, "reason": adjustment.reason})
    log("admin", f"Updated product {cola.name}", "UPDATE", "product", cola.id, 30,
        old={"sale_price": "0.55"}, new={"sale_price": str(cola.sale_price)})
    log("admin", f"Approved request {request.request_no}", "UPDATE", "purchase_requests", request.id, 7,
        old={"status": "Pending"}, new={"status": request.status, "approved_by": request.approved_by})
    log("stockmanager", f"Created transfer {transfer.reference_no}", "CREATE", "product_transfers", transfer.id, 6,
        new={"reference_no": transfer.reference_no, "from_warehouse": "WH001", "to_warehouse": "WH002"})
    log("admin", "Signed in", "LOGIN", "user", users["admin"].id, 2)
    log("admin", "Signed out", "LOGOUT", "user", users["admin"].id, 2)


def _seed_stock(session, data, movements):
    for product in data["products"].values():
        for warehouse in data["warehouses"]:
            qty = compute_stock_qty(
                BASE_STOCK, movements.get((product.id, warehouse.id), [])
            )
            stock = session.exec(
                select(WarehouseStock).where(
                    WarehouseStock.product_id == product.id,
                    WarehouseStock.warehouse_id == warehouse.id,
                )
            ).first()
            if stock is None:
                session.add(WarehouseStock(
                    product_id=product.id,
                    warehouse_id=warehouse.id,
                    qty=qty,
                ))
            else:
                stock.qty = qty
                session.add(stock)
    session.commit()


def _days_ago(days: int) -> datetime:
    return datetime.now(timezone.utc) - timedelta(days=days)


def _warehouse(data, reference_no: str) -> Warehouse:
    return next(w for w in data["warehouses"] if w.reference_no == reference_no)


def _has_items(session: Session, model, parent_id: int, field: str = "purchase_id") -> bool:
    return session.exec(
        select(model).where(getattr(model, field) == parent_id)
    ).first() is not None


def create_test_data():
    with Session(engine) as session:
        data = _seed_master(session)
        movements: dict[tuple[int, int], list[int]] = {}
        _seed_purchases(session, data, movements)
        _seed_sales(session, data, movements)
        _seed_transfers(session, data, movements)
        _seed_adjustments(session, data, movements)
        _seed_purchase_requests(session, data)
        _seed_audit_logs(session, data)
        _seed_stock(session, data, movements)


if __name__ == "__main__":
    create_test_data()
    print("Test data seeded successfully!")