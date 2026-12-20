from __future__ import annotations

import json
import os
import uuid
import logging
import hashlib
import secrets
import urllib.request
import urllib.error
from datetime import date, datetime, timezone, timedelta
from decimal import Decimal
from pathlib import Path
from typing import Generator
from zoneinfo import ZoneInfo

from dotenv import load_dotenv
from fastapi import Depends, FastAPI, File, Form, Header, HTTPException, Query, UploadFile, status
from fastapi.responses import FileResponse
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import Boolean, Date, DateTime, Integer, Numeric, String, Text, create_engine, select
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column, sessionmaker

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./digi_hamkar.db")
# Supabase/Render commonly provides postgres:// or postgresql:// URLs.
# Force SQLAlchemy to use psycopg 3, which is installed in requirements.txt.
if DATABASE_URL.startswith("postgres://"):
    DATABASE_URL = DATABASE_URL.replace("postgres://", "postgresql+psycopg://", 1)
elif DATABASE_URL.startswith("postgresql://"):
    DATABASE_URL = DATABASE_URL.replace("postgresql://", "postgresql+psycopg://", 1)
ADMIN_API_KEY = os.getenv("ADMIN_API_KEY", "change-this-before-deploy")
CORS_ORIGINS = [x.strip() for x in os.getenv("CORS_ORIGINS", "*").split(",") if x.strip()]
UPLOAD_DIR = Path(os.getenv("UPLOAD_DIR", str(Path(__file__).resolve().parents[1] / "uploads")))
UPLOAD_DIR.mkdir(parents=True, exist_ok=True)
MAX_RECEIPT_BYTES = 5 * 1024 * 1024
ALLOWED_RECEIPT_TYPES = {"image/jpeg", "image/png", "image/webp"}
SMS_API_URL = os.getenv("SMS_API_URL", "").strip()
SMS_API_TOKEN = os.getenv("SMS_API_TOKEN", "").strip()
SMS_SENDER = os.getenv("SMS_SENDER", "").strip()
REMINDER_JOB_SECRET = os.getenv("REMINDER_JOB_SECRET", "").strip()
logger = logging.getLogger("digi_hamkar.sms")

if DATABASE_URL.startswith("sqlite"):
    engine_options = {"connect_args": {"check_same_thread": False}}
else:
    # Supabase pooler connections can go idle while Render free instances sleep.
    # Validate pooled connections and fail quickly instead of hanging product requests.
    engine_options = {
        "pool_pre_ping": True,
        "pool_recycle": 300,
        "pool_timeout": 15,
        "connect_args": {"connect_timeout": 10},
    }
engine = create_engine(DATABASE_URL, **engine_options)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


class Base(DeclarativeBase):
    pass


class Seller(Base):
    __tablename__ = "sellers"
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    name: Mapped[str] = mapped_column(String(160))
    phone: Mapped[str] = mapped_column(String(30), unique=True, index=True)
    email: Mapped[str | None] = mapped_column(String(180), nullable=True)
    api_key_hash: Mapped[str] = mapped_column(String(64), unique=True)
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, index=True)
    commission_rate: Mapped[Decimal] = mapped_column(Numeric(5, 2), default=Decimal("10.00"))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))


class Product(Base):
    __tablename__ = "products"
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    seller_id: Mapped[int | None] = mapped_column(Integer, nullable=True, index=True)
    title: Mapped[str] = mapped_column(String(180), index=True)
    description: Mapped[str] = mapped_column(Text, default="")
    price: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    image_url: Mapped[str | None] = mapped_column(String(1000), nullable=True)
    category: Mapped[str] = mapped_column(String(100), default="عمومی")
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, index=True)
    stock: Mapped[int | None] = mapped_column(Integer, nullable=True, default=None)
    bank_account_name: Mapped[str | None] = mapped_column(String(160), nullable=True)
    bank_card_number: Mapped[str | None] = mapped_column(String(32), nullable=True)
    bank_sheba: Mapped[str | None] = mapped_column(String(34), nullable=True)
    bank_pol: Mapped[str | None] = mapped_column(String(100), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))


class Order(Base):
    __tablename__ = "orders"
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    customer_name: Mapped[str] = mapped_column(String(160))
    phone: Mapped[str] = mapped_column(String(30), index=True)
    address: Mapped[str] = mapped_column(Text)
    items_json: Mapped[str] = mapped_column(Text)
    total_amount: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    status: Mapped[str] = mapped_column(String(30), default="new", index=True)
    payment_method: Mapped[str] = mapped_column(String(30), default="card_to_card")
    payment_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    receipt_path: Mapped[str | None] = mapped_column(String(500), nullable=True)
    payment_status: Mapped[str] = mapped_column(String(30), default="pending")
    due_date: Mapped[date | None] = mapped_column(Date, nullable=True)
    reminder_sent_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))


class SellerOrder(Base):
    __tablename__ = "seller_orders"
    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    order_id: Mapped[int] = mapped_column(Integer, index=True)
    seller_id: Mapped[int] = mapped_column(Integer, index=True)
    items_json: Mapped[str] = mapped_column(Text)
    subtotal: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    commission_rate: Mapped[Decimal] = mapped_column(Numeric(5, 2))
    platform_commission: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    seller_net: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    status: Mapped[str] = mapped_column(String(30), default="new", index=True)
    settlement_status: Mapped[str] = mapped_column(String(20), default="pending", index=True)
    settlement_paid_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True), nullable=True)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))


Base.metadata.create_all(bind=engine)

# Add new columns safely for databases created by earlier MVP versions.
from sqlalchemy import inspect, text
with engine.begin() as connection:
    existing = {column["name"] for column in inspect(engine).get_columns("orders")}
    additions = {
        "payment_method": "VARCHAR(30) NOT NULL DEFAULT 'card_to_card'",
        "payment_date": "DATE",
        "receipt_path": "VARCHAR(500)",
        "payment_status": "VARCHAR(30) NOT NULL DEFAULT 'pending'",
    }
    for column, sql_type in additions.items():
        if column not in existing:
            connection.execute(text(f"ALTER TABLE orders ADD COLUMN {column} {sql_type}"))
    product_existing = {column["name"] for column in inspect(engine).get_columns("products")}
    if "seller_id" not in product_existing:
        connection.execute(text("ALTER TABLE products ADD COLUMN seller_id INTEGER"))
    if "stock" not in product_existing:
        connection.execute(text("ALTER TABLE products ADD COLUMN stock INTEGER"))
    seller_existing = {column["name"] for column in inspect(engine).get_columns("sellers")}
    if "commission_rate" not in seller_existing:
        connection.execute(text("ALTER TABLE sellers ADD COLUMN commission_rate NUMERIC(5, 2) NOT NULL DEFAULT 10.00"))
    product_additions = {
        "bank_account_name": "VARCHAR(160)",
        "bank_card_number": "VARCHAR(32)",
        "bank_sheba": "VARCHAR(34)",
        "bank_pol": "VARCHAR(100)",
    }
    for column, sql_type in product_additions.items():
        if column not in product_existing:
            connection.execute(text(f"ALTER TABLE products ADD COLUMN {column} {sql_type}"))
    order_existing = {column["name"] for column in inspect(engine).get_columns("orders")}
    for column, sql_type in {"due_date": "DATE", "reminder_sent_at": "TIMESTAMP"}.items():
        if column not in order_existing:
            connection.execute(text(f"ALTER TABLE orders ADD COLUMN {column} {sql_type}"))

app = FastAPI(title="Digi Hamkar API", description="هسته پلتفرم فروشگاهی دیجی همکار", version="0.6.0")
app.add_middleware(
    CORSMiddleware,
    allow_origins=CORS_ORIGINS if "*" not in CORS_ORIGINS else ["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class SellerCreate(BaseModel):
    name: str = Field(min_length=2, max_length=160)
    phone: str = Field(min_length=8, max_length=30)
    email: str | None = None
    commission_rate: Decimal = Field(default=Decimal("10.00"), ge=0, le=100)


class SellerUpdate(BaseModel):
    is_active: bool | None = None
    commission_rate: Decimal | None = Field(default=None, ge=0, le=100)


class ProductUpdate(BaseModel):
    title: str | None = Field(default=None, min_length=2, max_length=180)
    description: str | None = None
    price: Decimal | None = Field(default=None, gt=0)
    image_url: str | None = None
    category: str | None = None
    is_active: bool | None = None
    stock: int | None = Field(default=None, ge=0)
    bank_account_name: str | None = None
    bank_card_number: str | None = None
    bank_sheba: str | None = None
    bank_pol: str | None = None


class ProductCreate(BaseModel):
    title: str = Field(min_length=2, max_length=180)
    description: str = ""
    price: Decimal = Field(gt=0)
    image_url: str | None = None
    category: str = "عمومی"
    bank_account_name: str | None = None
    bank_card_number: str | None = None
    bank_sheba: str | None = None
    bank_pol: str | None = None
    seller_id: int | None = None
    stock: int | None = Field(default=None, ge=0)


class ProductOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)
    id: int
    seller_id: int | None = None
    title: str
    description: str
    price: Decimal
    image_url: str | None
    category: str
    is_active: bool
    stock: int | None = None
    bank_account_name: str | None = None
    bank_card_number: str | None = None
    bank_sheba: str | None = None
    bank_pol: str | None = None


class OrderItem(BaseModel):
    product_id: int
    quantity: int = Field(ge=1, le=100)


class OrderStatusUpdate(BaseModel):
    status: str = Field(pattern="^(new|processing|shipped|completed|cancelled)$")


class PaymentStatusUpdate(BaseModel):
    payment_status: str = Field(pattern="^(pending|verified|rejected|unpaid)$")


class SellerSettlementUpdate(BaseModel):
    settlement_status: str = Field(pattern="^(pending|paid)$")


class OrderOut(BaseModel):
    id: int
    customer_name: str
    phone: str
    address: str
    total_amount: Decimal
    status: str
    payment_method: str
    payment_date: date | None
    due_date: date | None
    receipt_url: str | None
    payment_status: str
    created_at: datetime


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def require_admin(x_admin_api_key: str | None = Header(default=None)) -> None:
    if not ADMIN_API_KEY or ADMIN_API_KEY == "change-this-before-deploy":
        raise HTTPException(status_code=503, detail="ابتدا ADMIN_API_KEY امن را در تنظیمات سرور قرار دهید.")
    if x_admin_api_key != ADMIN_API_KEY:
        raise HTTPException(status_code=401, detail="کلید مدیریت نامعتبر است.")



def require_seller(x_seller_api_key: str | None = Header(default=None), db: Session = Depends(get_db)) -> Seller:
    if not x_seller_api_key:
        raise HTTPException(status_code=401, detail="کلید فروشنده ارسال نشده است.")
    key_hash = hashlib.sha256(x_seller_api_key.encode("utf-8")).hexdigest()
    seller = db.scalar(select(Seller).where(Seller.api_key_hash == key_hash, Seller.is_active.is_(True)))
    if not seller:
        raise HTTPException(status_code=401, detail="کلید فروشنده نامعتبر یا غیرفعال است.")
    return seller


def order_out(order: Order) -> dict:
    return {
        "id": order.id, "customer_name": order.customer_name, "phone": order.phone,
        "address": order.address, "total_amount": order.total_amount, "status": order.status,
        "payment_method": order.payment_method, "payment_date": order.payment_date,
        "due_date": order.due_date,
        "items": json.loads(order.items_json) if order.items_json else [],
        "receipt_url": f"/api/v1/admin/orders/{order.id}/receipt" if order.receipt_path else None,
        "payment_status": order.payment_status, "created_at": order.created_at,
    }






def apply_order_status(order: Order, new_status: str, db: Session) -> None:
    if order.status == new_status:
        return
    snapshots = json.loads(order.items_json or "[]")
    quantities: dict[int, int] = {}
    for item in snapshots:
        pid = int(item["product_id"])
        quantities[pid] = quantities.get(pid, 0) + int(item.get("quantity", 1))
    products = {p.id: p for p in db.scalars(select(Product).where(Product.id.in_(list(quantities.keys())))).all()}
    if order.status != "cancelled" and new_status == "cancelled":
        for pid, qty in quantities.items():
            product = products.get(pid)
            if product and product.stock is not None:
                product.stock += qty
    elif order.status == "cancelled" and new_status != "cancelled":
        for pid, qty in quantities.items():
            product = products.get(pid)
            if product and product.stock is not None and product.stock < qty:
                raise HTTPException(status_code=409, detail=f"موجودی محصول «{product.title}» برای فعال‌سازی مجدد سفارش کافی نیست.")
        for pid, qty in quantities.items():
            product = products.get(pid)
            if product and product.stock is not None:
                product.stock -= qty
    order.status = new_status

def send_payment_reminder(phone: str, message: str) -> None:
    if not SMS_API_URL or not SMS_API_TOKEN:
        raise RuntimeError("SMS_API_URL و SMS_API_TOKEN تنظیم نشده‌اند.")
    payload = json.dumps({"to": phone, "message": message, "from": SMS_SENDER or None}, ensure_ascii=False).encode("utf-8")
    request = urllib.request.Request(
        SMS_API_URL, data=payload, method="POST",
        headers={"Authorization": f"Bearer {SMS_API_TOKEN}", "Content-Type": "application/json"},
    )
    with urllib.request.urlopen(request, timeout=20) as response:
        if response.status < 200 or response.status >= 300:
            raise RuntimeError(f"SMS provider returned HTTP {response.status}")


def send_seller_order_notification(seller: Seller, order_id: int) -> None:
    message = (
        f"فروشنده گرامی {seller.name}، یک سفارش جدید با کد سفارش {order_id} "
        "برای محصولات شما در پنل فروشنده دیجی همکار ثبت شده است. "
        "لطفاً برای مشاهده جزئیات و پیگیری، وارد پنل فروشنده شوید."
    )
    send_payment_reminder(seller.phone, message)


@app.post("/internal/jobs/payment-reminders")
def send_due_payment_reminders(x_job_secret: str | None = Header(default=None), db: Session = Depends(get_db)) -> dict:
    if not REMINDER_JOB_SECRET or x_job_secret != REMINDER_JOB_SECRET:
        raise HTTPException(status_code=401, detail="دسترسی این عملیات مجاز نیست.")
    target_date = datetime.now(ZoneInfo(os.getenv("PAYMENT_TIMEZONE", "Asia/Tehran"))).date() + timedelta(days=2)
    due_orders = list(db.scalars(select(Order).where(
        Order.due_date == target_date,
        Order.reminder_sent_at.is_(None),
        Order.payment_status.in_(["unpaid", "pending", "rejected"]),
        Order.status != "cancelled",
    )).all())
    sent, failed = 0, 0
    for order in due_orders:
        message = f"{order.customer_name} عزیز، موعد پرداخت سفارش شماره {order.id} به مبلغ {order.total_amount:,.0f} تومان، دو روز دیگر ({target_date.isoformat()}) است. لطفاً برای پرداخت در موعد مقرر اقدام کنید."
        try:
            send_payment_reminder(order.phone, message)
            order.reminder_sent_at = datetime.now(timezone.utc)
            sent += 1
        except Exception:
            logger.exception("Payment reminder failed for order %s", order.id)
            failed += 1
    db.commit()
    return {"target_date": target_date.isoformat(), "matched": len(due_orders), "sent": sent, "failed": failed}


@app.get("/")
def root() -> dict:
    return {"name": "Digi Hamkar API", "version": app.version, "docs": "/docs"}


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "project": "Digi Hamkar", "version": app.version}


@app.get("/health/db")
def database_health(db: Session = Depends(get_db)) -> dict:
    # Separate readiness check: confirms the API can actually reach Supabase.
    db.execute(select(1))
    return {"status": "ok", "database": "connected", "project": "Digi Hamkar"}


@app.get("/api/v1/products", response_model=list[ProductOut])
def list_products(q: str | None = Query(default=None, max_length=100), category: str | None = None,
                  limit: int = Query(default=20, ge=1, le=100), offset: int = Query(default=0, ge=0),
                  db: Session = Depends(get_db)) -> list[Product]:
    stmt = select(Product).where(Product.is_active.is_(True)).order_by(Product.id.desc())
    if q:
        stmt = stmt.where(Product.title.ilike(f"%{q}%"))
    if category:
        stmt = stmt.where(Product.category == category)
    return list(db.scalars(stmt.offset(offset).limit(limit)).all())


@app.get("/api/v1/products/{product_id}", response_model=ProductOut)
def get_product(product_id: int, db: Session = Depends(get_db)) -> Product:
    product = db.get(Product, product_id)
    if not product or not product.is_active:
        raise HTTPException(status_code=404, detail="محصول پیدا نشد.")
    return product



@app.post("/api/v1/admin/sellers", dependencies=[Depends(require_admin)])
def create_seller(payload: SellerCreate, db: Session = Depends(get_db)) -> dict:
    if db.scalar(select(Seller).where(Seller.phone == payload.phone)):
        raise HTTPException(status_code=409, detail="برای این شماره موبایل قبلاً فروشنده ثبت شده است.")
    raw_key = "dhs_" + secrets.token_urlsafe(36)
    seller = Seller(**payload.model_dump(), api_key_hash=hashlib.sha256(raw_key.encode("utf-8")).hexdigest())
    db.add(seller)
    db.commit()
    db.refresh(seller)
    return {"seller": {"id": seller.id, "name": seller.name, "phone": seller.phone,
                       "email": seller.email, "is_active": seller.is_active, "commission_rate": seller.commission_rate, "created_at": seller.created_at},
            "api_key": raw_key, "warning": "این کلید فقط همین یک‌بار نمایش داده می‌شود؛ آن را محرمانه نگه دارید."}


@app.get("/api/v1/admin/sellers", dependencies=[Depends(require_admin)])
def admin_list_sellers(db: Session = Depends(get_db)) -> list[dict]:
    sellers = list(db.scalars(select(Seller).order_by(Seller.id.desc())).all())
    result = []
    for seller in sellers:
        count = len(list(db.scalars(select(Product.id).where(Product.seller_id == seller.id)).all()))
        result.append({"id": seller.id, "name": seller.name, "phone": seller.phone,
                       "email": seller.email, "is_active": seller.is_active, "commission_rate": seller.commission_rate, "product_count": count})
    return result


@app.patch("/api/v1/admin/sellers/{seller_id}", dependencies=[Depends(require_admin)])
def update_seller(seller_id: int, payload: SellerUpdate, db: Session = Depends(get_db)) -> dict:
    seller = db.get(Seller, seller_id)
    if not seller:
        raise HTTPException(status_code=404, detail="فروشنده پیدا نشد.")
    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(seller, key, value)
    db.commit()
    return {"id": seller.id, "is_active": seller.is_active, "commission_rate": seller.commission_rate}


@app.get("/api/v1/seller/me")
def seller_me(seller: Seller = Depends(require_seller)) -> dict:
    return {"id": seller.id, "name": seller.name, "phone": seller.phone, "email": seller.email, "commission_rate": seller.commission_rate}


@app.get("/api/v1/seller/products", response_model=list[ProductOut])
def seller_products(seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> list[Product]:
    return list(db.scalars(select(Product).where(Product.seller_id == seller.id).order_by(Product.id.desc())).all())


@app.patch("/api/v1/seller/products/{product_id}", response_model=ProductOut)
def seller_update_product(product_id: int, payload: ProductUpdate, seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> Product:
    product = db.get(Product, product_id)
    if not product or product.seller_id != seller.id:
        raise HTTPException(status_code=404, detail="محصول پیدا نشد.")
    for key, value in payload.model_dump(exclude_unset=True).items():
        setattr(product, key, value)
    db.commit()
    db.refresh(product)
    return product


@app.delete("/api/v1/seller/products/{product_id}")
def seller_delete_product(product_id: int, seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> dict:
    product = db.get(Product, product_id)
    if not product or product.seller_id != seller.id:
        raise HTTPException(status_code=404, detail="محصول پیدا نشد.")
    product.is_active = False
    db.commit()
    return {"id": product.id, "is_active": False, "message": "محصول غیرفعال شد."}


@app.post("/api/v1/seller/products", response_model=ProductOut)
def seller_create_product(payload: ProductCreate, seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> Product:
    data = payload.model_dump()
    data.pop("seller_id", None)
    product = Product(**data, seller_id=seller.id)
    db.add(product)
    db.commit()
    db.refresh(product)
    return product


@app.get("/api/v1/seller/reports")
def seller_reports(seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> dict:
    seller_orders = list(db.scalars(select(SellerOrder).where(SellerOrder.seller_id == seller.id)).all())
    completed = [so for so in seller_orders if so.status == "completed"]
    paid = [so for so in seller_orders if (db.get(Order, so.order_id) and db.get(Order, so.order_id).payment_status == "verified")]
    def total(rows: list[SellerOrder], field: str) -> Decimal:
        return sum((Decimal(str(getattr(row, field))) for row in rows), Decimal("0"))
    paid_net = total(paid, "seller_net")
    settled_net = total([row for row in paid if row.settlement_status == "paid"], "seller_net")
    return {
        "commission_rate_current": seller.commission_rate,
        "completed_orders": len(completed),
        "completed_sales_unpaid_or_unverified": total([row for row in completed if row not in paid], "subtotal"),
        "paid_orders": len(paid),
        "paid_gross_sales": total(paid, "subtotal"),
        "paid_platform_commission": total(paid, "platform_commission"),
        "paid_seller_net": paid_net,
        "settled_amount": settled_net,
        "unsettled_payable": paid_net - settled_net,
    }


@app.get("/api/v1/seller/orders")
def seller_orders(seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> list[dict]:
    result = []
    rows = list(db.scalars(select(SellerOrder).where(SellerOrder.seller_id == seller.id).order_by(SellerOrder.id.desc())).all())
    for row in rows:
        order = db.get(Order, row.order_id)
        if not order:
            continue
        result.append({
            "id": row.id, "order_id": order.id, "customer_name": order.customer_name,
            "phone": order.phone, "address": order.address,
            "items": json.loads(row.items_json or "[]"), "seller_total": row.subtotal,
            "commission_rate": row.commission_rate, "platform_commission": row.platform_commission,
            "seller_net": row.seller_net, "status": row.status,
            "payment_method": order.payment_method, "payment_status": order.payment_status,
            "due_date": order.due_date, "settlement_status": row.settlement_status,
            "created_at": row.created_at,
        })
    return result


@app.patch("/api/v1/seller/orders/{seller_order_id}/status")
def seller_update_order_status(seller_order_id: int, payload: OrderStatusUpdate,
                               seller: Seller = Depends(require_seller), db: Session = Depends(get_db)) -> dict:
    row = db.get(SellerOrder, seller_order_id)
    if not row or row.seller_id != seller.id:
        raise HTTPException(status_code=404, detail="سفارش فروشنده پیدا نشد.")
    if row.status == "cancelled" and payload.status != "cancelled":
        raise HTTPException(status_code=409, detail="فعال‌سازی مجدد سفارش لغوشده باید از پنل مدیریت انجام شود.")
    row.status = payload.status
    db.commit()
    return {"id": row.id, "order_id": row.order_id, "status": row.status}


@app.get("/api/v1/admin/seller-orders", dependencies=[Depends(require_admin)])
def admin_seller_orders(db: Session = Depends(get_db)) -> list[dict]:
    result = []
    for row in db.scalars(select(SellerOrder).order_by(SellerOrder.id.desc())).all():
        order, seller = db.get(Order, row.order_id), db.get(Seller, row.seller_id)
        result.append({
            "id": row.id, "order_id": row.order_id, "seller_id": row.seller_id,
            "seller_name": seller.name if seller else None, "seller_phone": seller.phone if seller else None,
            "subtotal": row.subtotal, "commission_rate": row.commission_rate,
            "platform_commission": row.platform_commission, "seller_net": row.seller_net,
            "status": row.status, "payment_status": order.payment_status if order else None,
            "settlement_status": row.settlement_status, "settlement_paid_at": row.settlement_paid_at,
        })
    return result


@app.patch("/api/v1/admin/seller-orders/{seller_order_id}/settlement", dependencies=[Depends(require_admin)])
def admin_update_seller_settlement(seller_order_id: int, payload: SellerSettlementUpdate,
                                   db: Session = Depends(get_db)) -> dict:
    row = db.get(SellerOrder, seller_order_id)
    if not row:
        raise HTTPException(status_code=404, detail="سفارش فروشنده پیدا نشد.")
    order = db.get(Order, row.order_id)
    if payload.settlement_status == "paid" and (not order or order.payment_status != "verified"):
        raise HTTPException(status_code=409, detail="تسویه فقط پس از تأیید پرداخت مشتری مجاز است.")
    row.settlement_status = payload.settlement_status
    row.settlement_paid_at = datetime.now(timezone.utc) if payload.settlement_status == "paid" else None
    db.commit()
    return {"id": row.id, "settlement_status": row.settlement_status, "settlement_paid_at": row.settlement_paid_at}


@app.post("/api/v1/admin/products", response_model=ProductOut, dependencies=[Depends(require_admin)])
def create_product(payload: ProductCreate, db: Session = Depends(get_db)) -> Product:
    data = payload.model_dump()
    if data.get("seller_id") is not None and not db.get(Seller, data["seller_id"]):
        raise HTTPException(status_code=404, detail="فروشنده انتخاب‌شده پیدا نشد.")
    product = Product(**data)
    db.add(product)
    db.commit()
    db.refresh(product)
    return product


@app.get("/api/v1/admin/products", response_model=list[ProductOut], dependencies=[Depends(require_admin)])
def admin_list_products(db: Session = Depends(get_db)) -> list[Product]:
    return list(db.scalars(select(Product).order_by(Product.id.desc())).all())


@app.get("/api/v1/admin/orders", dependencies=[Depends(require_admin)])
def list_orders(order_status: str | None = Query(default=None, alias="status"),
                db: Session = Depends(get_db)) -> list[dict]:
    stmt = select(Order).order_by(Order.id.desc())
    if order_status:
        stmt = stmt.where(Order.status == order_status)
    return [order_out(order) for order in db.scalars(stmt).all()]


@app.patch("/api/v1/admin/orders/{order_id}/status", dependencies=[Depends(require_admin)])
def update_order_status(order_id: int, payload: OrderStatusUpdate, db: Session = Depends(get_db)) -> dict:
    order = db.get(Order, order_id)
    if not order:
        raise HTTPException(status_code=404, detail="سفارش پیدا نشد.")
    apply_order_status(order, payload.status, db)
    db.commit()
    db.refresh(order)
    return order_out(order)


@app.get("/api/v1/admin/orders/{order_id}/receipt", dependencies=[Depends(require_admin)])
def get_order_receipt(order_id: int, db: Session = Depends(get_db)) -> FileResponse:
    order = db.get(Order, order_id)
    if not order or not order.receipt_path:
        raise HTTPException(status_code=404, detail="رسید این سفارش پیدا نشد.")
    path = UPLOAD_DIR / order.receipt_path
    if not path.is_file():
        raise HTTPException(status_code=404, detail="فایل رسید در فضای ذخیره‌سازی موجود نیست.")
    media_type = {".jpg": "image/jpeg", ".png": "image/png", ".webp": "image/webp"}.get(path.suffix.lower(), "application/octet-stream")
    return FileResponse(path, media_type=media_type, filename=f"order-{order_id}-receipt{path.suffix}")


@app.patch("/api/v1/admin/orders/{order_id}/payment", dependencies=[Depends(require_admin)])
def update_payment_status(order_id: int, payload: PaymentStatusUpdate, db: Session = Depends(get_db)) -> dict:
    order = db.get(Order, order_id)
    if not order:
        raise HTTPException(status_code=404, detail="سفارش پیدا نشد.")
    order.payment_status = payload.payment_status
    db.commit()
    db.refresh(order)
    return order_out(order)


@app.post("/api/v1/orders", status_code=status.HTTP_201_CREATED)
async def create_order(
    customer_name: str = Form(min_length=2, max_length=160),
    phone: str = Form(min_length=8, max_length=30),
    address: str = Form(min_length=5),
    items: str = Form(),
    payment_method: str = Form(),
    payment_date: date | None = Form(default=None),
    due_date: date | None = Form(default=None),
    receipt: UploadFile | None = File(default=None),
    db: Session = Depends(get_db),
) -> dict:
    allowed_methods = {"card_to_card", "pol", "sheba", "escrow", "credit"}
    if payment_method not in allowed_methods:
        raise HTTPException(status_code=422, detail="روش پرداخت معتبر نیست.")
    try:
        order_items = [OrderItem(**item) for item in json.loads(items)]
    except Exception:
        raise HTTPException(status_code=422, detail="فهرست محصولات سفارش معتبر نیست.")
    if not order_items:
        raise HTTPException(status_code=422, detail="سبد خرید خالی است.")
    if payment_method in {"card_to_card", "pol", "sheba"} and receipt is None:
        raise HTTPException(status_code=400, detail="برای پرداخت بانکی، بارگذاری تصویر رسید الزامی است.")
    if payment_method in {"escrow", "credit"} and due_date is None:
        raise HTTPException(status_code=400, detail="تاریخ سررسید پرداخت را مشخص کنید.")
    if receipt and receipt.filename:
        if receipt.content_type not in ALLOWED_RECEIPT_TYPES:
            raise HTTPException(status_code=400, detail="فرمت رسید باید JPG، PNG یا WEBP باشد.")
        content = await receipt.read(MAX_RECEIPT_BYTES + 1)
        if len(content) > MAX_RECEIPT_BYTES:
            raise HTTPException(status_code=400, detail="حجم تصویر رسید نباید بیشتر از ۵ مگابایت باشد.")
        extension = {"image/jpeg": ".jpg", "image/png": ".png", "image/webp": ".webp"}[receipt.content_type]
        filename = f"{uuid.uuid4().hex}{extension}"
        (UPLOAD_DIR / filename).write_bytes(content)
    else:
        filename = None

    product_ids = [item.product_id for item in order_items]
    products = {p.id: p for p in db.scalars(select(Product).where(Product.id.in_(product_ids), Product.is_active.is_(True))).all()}
    if len(products) != len(set(product_ids)):
        if filename:
            (UPLOAD_DIR / filename).unlink(missing_ok=True)
        raise HTTPException(status_code=400, detail="یک یا چند محصول موجود نیست.")
    requested_quantities: dict[int, int] = {}
    for item in order_items:
        requested_quantities[item.product_id] = requested_quantities.get(item.product_id, 0) + item.quantity
    for product_id, requested_quantity in requested_quantities.items():
        product = products[product_id]
        if product.stock is not None and product.stock < requested_quantity:
            raise HTTPException(status_code=409, detail=f"موجودی محصول «{product.title}» کافی نیست. موجودی فعلی: {product.stock}")
    for item in order_items:
        product = products[item.product_id]
        if payment_method == "card_to_card" and (not product.bank_card_number or not product.bank_account_name):
            raise HTTPException(status_code=400, detail=f"اطلاعات کارت بانکی فروشنده برای محصول «{product.title}» کامل نیست.")
        if payment_method == "sheba" and (not product.bank_sheba or not product.bank_account_name):
            raise HTTPException(status_code=400, detail=f"شماره شبای فروشنده برای محصول «{product.title}» ثبت نشده است.")
        if payment_method == "pol" and (not product.bank_pol or not product.bank_account_name):
            raise HTTPException(status_code=400, detail=f"اطلاعات انتقال پل فروشنده برای محصول «{product.title}» ثبت نشده است.")
    total = sum((products[item.product_id].price * item.quantity for item in order_items), Decimal("0"))
    item_snapshots = []
    for item in order_items:
        product = products[item.product_id]
        item_snapshots.append({
            **item.model_dump(), "seller_id": product.seller_id, "title": product.title, "unit_price": str(product.price),
            "bank_account_name": product.bank_account_name,
            "bank_card_number": product.bank_card_number,
            "bank_sheba": product.bank_sheba, "bank_pol": product.bank_pol,
        })
    for product_id, requested_quantity in requested_quantities.items():
        product = products[product_id]
        if product.stock is not None:
            product.stock -= requested_quantity
    order = Order(
        customer_name=customer_name, phone=phone, address=address,
        items_json=json.dumps(item_snapshots, ensure_ascii=False),
        total_amount=total, status="new", payment_method=payment_method,
        payment_date=payment_date if payment_method in {"card_to_card", "pol", "sheba"} else None,
        due_date=due_date if payment_method in {"escrow", "credit"} else None,
        receipt_path=filename,
        payment_status="pending" if payment_method in {"card_to_card", "pol", "sheba"} else "unpaid",
    )
    db.add(order)
    db.commit()
    db.refresh(order)

    # Freeze each seller's items, commission rate and net amount at order time.
    grouped_items: dict[int, list[dict]] = {}
    for snapshot in item_snapshots:
        if snapshot.get("seller_id") is not None:
            grouped_items.setdefault(int(snapshot["seller_id"]), []).append(snapshot)
    for seller_id, seller_items in grouped_items.items():
        seller = db.get(Seller, seller_id)
        if not seller:
            continue
        subtotal = sum((Decimal(str(item["unit_price"])) * int(item["quantity"]) for item in seller_items), Decimal("0"))
        rate = Decimal(str(seller.commission_rate))
        commission_amount = (subtotal * rate / Decimal("100")).quantize(Decimal("0.01"))
        db.add(SellerOrder(
            order_id=order.id, seller_id=seller_id,
            items_json=json.dumps(seller_items, ensure_ascii=False),
            subtotal=subtotal, commission_rate=rate,
            platform_commission=commission_amount, seller_net=subtotal - commission_amount,
            status="new", settlement_status="pending",
        ))
    db.commit()

    # Notify each distinct seller represented in this order exactly once.
    seller_ids = sorted(grouped_items.keys())
    sms_sent = 0
    sms_failed = 0
    for seller_id in seller_ids:
        seller = db.get(Seller, seller_id)
        if not seller or not seller.phone:
            continue
        try:
            send_seller_order_notification(seller, order.id)
            sms_sent += 1
        except Exception:
            # SMS delivery must never roll back or hide a successfully-created order.
            logger.exception("New-order SMS failed for seller %s, order %s", seller_id, order.id)
            sms_failed += 1

    response = order_out(order)
    response["seller_notifications_sent"] = sms_sent
    response["seller_notifications_failed"] = sms_failed
    return response


ADMIN_DIR = Path(__file__).resolve().parents[2] / "admin"
if ADMIN_DIR.exists():
    app.mount("/admin", StaticFiles(directory=str(ADMIN_DIR), html=True), name="admin")
SELLER_DIR = Path(__file__).resolve().parents[2] / "seller"
if SELLER_DIR.exists():
    app.mount("/seller", StaticFiles(directory=str(SELLER_DIR), html=True), name="seller")
