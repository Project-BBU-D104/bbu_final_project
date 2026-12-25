from fastapi import HTTPException
from sqlmodel import Session, select
from app.models.customer import Customer
from app.schemas.customer.customer import CustomerCreate, CustomerUpdate
from datetime import datetime, timezone

WALK_IN_MANAGED_DETAIL = "The Walk-in customer is managed by the system."


def ensure_walk_in_customer(session: Session):
    customer = session.exec(select(Customer).where(Customer.is_walk_in == True)).first()
    if customer is None:
        customer = Customer(
            name="Walk-in Customer",
            phone="",
            address="",
            photo="",
            is_active=True,
            is_walk_in=True,
        )
        session.add(customer)
        session.commit()
        session.refresh(customer)
    return customer


def create_customer(session: Session, customer: CustomerCreate):
    db_customer = Customer.from_orm(customer)
    session.add(db_customer)
    session.commit()
    session.refresh(db_customer)
    return db_customer

def get_all_customer(session: Session):
    return session.exec(select(Customer).where(Customer.is_walk_in == False)).all()

def get_customer(session: Session, customer_id: int):
    customer = session.get(Customer, customer_id)
    if customer and customer.is_walk_in:
        return None
    return customer

def update_customer(session: Session, customer_id: int, customer: CustomerUpdate):
    db_customer = session.get(Customer, customer_id)
    if db_customer and db_customer.is_walk_in:
        raise HTTPException(status_code=400, detail=WALK_IN_MANAGED_DETAIL)
    if db_customer:
        if customer.name is not None:
            db_customer.name = customer.name
        if customer.photo is not None:
            db_customer.photo = customer.photo
        if customer.is_active is not None:
            db_customer.is_active = customer.is_active
        if customer.phone is not None:
            db_customer.phone = customer.phone
        if customer.address is not None:
            db_customer.address = customer.address

        db_customer.updated_at = datetime.now(timezone.utc)
        session.add(db_customer)
        session.commit()
        session.refresh(db_customer)
    return db_customer

def delete_customer(session: Session, customer_id: int):
    customer = session.get(Customer, customer_id)
    if customer and customer.is_walk_in:
        raise HTTPException(status_code=400, detail=WALK_IN_MANAGED_DETAIL)
    if customer:
        session.delete(customer)
        session.commit()
    return customer
