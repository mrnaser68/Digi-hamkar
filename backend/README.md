# بک‌اند دیجی همکار

## اجرای محلی
1. Python 3.11 یا جدیدتر نصب باشد.
2. در این پوشه محیط مجازی بسازید و وابستگی‌ها را نصب کنید:
   `python -m venv .venv`
   - ویندوز: `.venv\\Scripts\\activate`
   - لینوکس/macOS: `source .venv/bin/activate`
   `pip install -r requirements.txt`
3. فایل `.env.example` را به `.env` کپی کنید و برای اجرای امن، `ADMIN_API_KEY` را تغییر دهید.
4. متغیرهای محیطی فایل `.env` را در محیط اجرا بارگذاری کنید.
5. اجرا: `uvicorn app.main:app --reload`

مستندات API پس از اجرا در مسیر `/docs` و وضعیت سرویس در `/health` است.

## مسیرهای نسخه اول
- `GET /api/v1/products` فهرست محصولات فعال
- `GET /api/v1/products/{id}` جزئیات محصول
- `POST /api/v1/orders` ثبت سفارش
- `POST /api/v1/admin/products` افزودن محصول با هدر `X-Admin-API-Key`
- `GET /api/v1/admin/orders` مشاهده سفارش‌ها با هدر مدیریت

به‌صورت پیش‌فرض SQLite برای راه‌اندازی سریع استفاده می‌شود. برای PostgreSQL، مقدار `DATABASE_URL` را تنظیم کنید. این نسخه اسکلت MVP است و پیش از استفاده تجاری باید احراز هویت مشتری/مدیر، پرداخت، کنترل موجودی، محدودسازی درخواست و سیاست‌های امنیتی تکمیل شوند.
