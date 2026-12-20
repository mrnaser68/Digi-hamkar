from __future__ import annotations

import os
from dotenv import load_dotenv
from datetime import datetime, timezone
from decimal import Decimal
from typing import Generator
from pathlib import Path

from fastapi import Depends, FastAPI, Header, HTTPException, Query, status
from fastapi.middleware.cors import CORSMiddleware
from fastapi.staticfiles import StaticFiles
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import Boolean, DateTime, Integer, Numeric, String, Text, create_engine, select
from sqlalchemy.orm import DeclarativeBase, Mapped, Session, mapped_column, sessionmaker

load_dotenv()

DATABASE_URL = os.getenv("DATABASE_URL", "sqlite:///./digi_hamkar.db")
ADMIN_API_KEY = os.getenv("ADMIN_API_KEY", "change-this-before-deploy")
CORS_ORIGINS = [x.strip() for x in os.getenv("CORS_ORIGINS", "*").split(",") if x.strip()]

engine_options = {"connect_args": {"check_same_thread": False}} if DATABASE_URL.startswith("sqlite") else {}
engine = create_engine(DATABASE_URL, **engine_options)
SessionLocal = sessionmaker(bind=engine, autoflush=False, autocommit=False)


class Base(DeclarativeBase):
    pass


class Product(Base):
    __tablename__ = "products"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, index=True)
    title: Mapped[str] = mapped_column(String(180), index=True)
    description: Mapped[str] = mapped_column(Text, default="")
    price: Mapped[Decimal] = mapped_column(Numeric(14, 2))
    image_url: Mapped[str | None] = mapped_column(String(1000), nullable=True)
    category: Mapped[str] = mapped_column(String(100), default="عمومی")
    is_active: Mapped[bool] = mapped_column(Boolean, default=True, index=True)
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
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=lambda: datetime.now(timezone.utc))


Base.metadata.create_all(bind=engine)

app = FastAPI(
    title="Digi Hamkar API",
    description="هسته اولیه پلتفرم فروشگاهی دیجی همکار",
    version="0.1.0",
)

app.add_middleware(
    CORSMiddleware,
    allow_origins=CORS_ORIGINS if "*" not in CORS_ORIGINS else ["*"],
    allow_credentials=True,
    allow_methods=["*"],
    allow_headers=["*"],
)


class ProductCreate(BaseModel):
    title: str = Field(min_length=2, max_length=180)
    description: str = ""
    price: Decimal = Field(gt=0)
    image_url: str | None = None
    category: str = "عمومی"


class ProductOut(BaseModel):
    model_config = ConfigDict(from_attributes=True)

    id: int
    title: str
    description: str
    price: Decimal
    image_url: str | None
    category: str
    is_active: bool


class OrderItem(BaseModel):
    product_id: int
    quantity: int = Field(ge=1, le=100)


class OrderCreate(BaseModel):
    customer_name: str = Field(min_length=2, max_length=160)
    phone: str = Field(min_length=8, max_length=30)
    address: str = Field(min_length=5)
    items: list[OrderItem] = Field(min_length=1)


class OrderStatusUpdate(BaseModel):
    status: str = Field(pattern="^(new|processing|shipped|completed|cancelled)$")


class OrderOut(BaseModel):
    id: int
    customer_name: str
    phone: str
    address: str
    total_amount: Decimal
    status: str
    created_at: datetime


def get_db() -> Generator[Session, None, None]:
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()


def require_admin(x_admin_api_key: str | None = Header(default=None)) -> None:
    if not ADMIN_API_KEY or ADMIN_API_KEY == "change-this-before-deploy":
        raise HTTPException(
            status_code=status.HTTP_503_SERVICE_UNAVAILABLE,
            detail="ابتدا ADMIN_API_KEY امن را در تنظیمات سرور قرار دهید.",
        )
    if x_admin_api_key != ADMIN_API_KEY:
        raise HTTPException(status_code=status.HTTP_401_UNAUTHORIZED, detail="کلید مدیریت نامعتبر است.")


@app.get("/")
def root() -> dict:
    return {"name": "Digi Hamkar API", "version": app.version, "docs": "/docs"}


@app.get("/health")
def health() -> dict:
    return {"status": "ok", "project": "Digi Hamkar", "version": app.version}


@app.get("/api/v1/products", response_model=list[ProductOut])
def list_products(
    q: str | None = Query(default=None, max_length=100),
    category: str | None = None,
    limit: int = Query(default=20, ge=1, le=100),
    offset: int = Query(default=0, ge=0),
    db: Session = Depends(get_db),
) -> list[Product]:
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


@app.post("/api/v1/admin/products", response_model=ProductOut, dependencies=[Depends(require_admin)])
def create_product(payload: ProductCreate, db: Session = Depends(get_db)) -> Product:
    product = Product(**payload.model_dump())
    db.add(product)
    db.commit()
    db.refresh(product)
    return product


@app.get("/api/v1/admin/products", response_model=list[ProductOut], dependencies=[Depends(require_admin)])
def admin_list_products(db: Session = Depends(get_db)) -> list[Product]:
    return list(db.scalars(select(Product).order_by(Product.id.desc())).all())


@app.get("/api/v1/admin/orders", response_model=list[OrderOut], dependencies=[Depends(require_admin)])
def list_orders(
    order_status: str | None = Query(default=None, alias="status"),
    db: Session = Depends(get_db),
) -> list[Order]:
    stmt = select(Order).order_by(Order.id.desc())
    if order_status:
        stmt = stmt.where(Order.status == order_status)
    return list(db.scalars(stmt).all())


@app.patch("/api/v1/admin/orders/{order_id}/status", response_model=OrderOut, dependencies=[Depends(require_admin)])
def update_order_status(order_id: int, payload: OrderStatusUpdate, db: Session = Depends(get_db)) -> Order:
    order = db.get(Order, order_id)
    if not order:
        raise HTTPException(status_code=404, detail="سفارش پیدا نشد.")
    order.status = payload.status
    db.commit()
    db.refresh(order)
    return order


@app.post("/api/v1/orders", response_model=OrderOut, status_code=status.HTTP_201_CREATED)
def create_order(payload: OrderCreate, db: Session = Depends(get_db)) -> Order:
    product_ids = [item.product_id for item in payload.items]
    products = {
        product.id: product
        for product in db.scalars(select(Product).where(Product.id.in_(product_ids), Product.is_active.is_(True))).all()
    }
    if len(products) != len(set(product_ids)):
        raise HTTPException(status_code=400, detail="یک یا چند محصول موجود نیست.")
    total = sum((products[item.product_id].price * item.quantity for item in payload.items), Decimal("0"))
    order = Order(
        customer_name=payload.customer_name,
        phone=payload.phone,
        address=payload.address,
        items_json=__import__("json").dumps([item.model_dump() for item in payload.items], ensure_ascii=False),
        total_amount=total,
        status="new",
    )
    db.add(order)
    db.commit()
    db.refresh(order)
    return order


# پنل مدیریت به‌صورت فایل استاتیک از همان سرور API ارائه می‌شود.
ADMIN_DIR = Path(__file__).resolve().parents[2] / "admin"
if ADMIN_DIR.exists():
    app.mount("/admin", StaticFiles(directory=str(ADMIN_DIR), html=True), name="admin")
