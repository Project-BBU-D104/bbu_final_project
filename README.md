# Inventory Management System

This project is an inventory management system for managing products, categories, suppliers, customers, stock, sales, purchases, payments, users, roles, and warehouses.

It has two parts:

- `backend/` — A FastAPI backend that provides the API and stores data in MySQL.
- `frontend/` — A Flutter mobile/desktop/web interface that uses the backend API.

## Main technologies

- **Backend:** Python, FastAPI, SQLModel, MySQL, Alembic (migrations)
- **Frontend:** Flutter, Dart, GetX
- **Default language:** Khmer

## Project structure

```text
bbu_final_project/
├── backend/       # FastAPI API and database
└── frontend/      # Flutter application
```

## Prerequisites

- Python (tested with 3.13)
- A MySQL server (local or remote)
- Flutter SDK (tested with 3.50)

## How to run the backend

Open a terminal in the `backend` folder:

```bash
python -m venv .venv
# Activate: Windows
.venv\Scripts\activate
# Activate: Linux/macOS
source .venv/bin/activate

pip install -r requirements.txt
```

Create the database in MySQL:

```sql
CREATE DATABASE inventory_management;
```

Copy `backend/.env.example` to `backend/.env` and set:

```text
DATABASE_URL=mysql+pymysql://my_user:MyStrongPassword123@localhost:3306/inventory_management
SECRET_KEY=<random secret, e.g. output of: python -c "import secrets; print(secrets.token_hex(32))">
```

`TELEGRAM_BOT_TOKEN` / `TELEGRAM_CHAT_ID` are optional (low-stock alerts).

Apply migrations and seed data — **run the default-data seeder first**, because the admin seeder needs the system configuration it creates:

```bash
python -m alembic upgrade head
python -m app.seeders.create_default_data
python -m app.seeders.create_admin_user
```

Both seeders are idempotent (they skip records that already exist). Then start the server:

```bash
python -m uvicorn main:app --reload
```

The backend will run at `http://127.0.0.1:8000`.

API documentation is available at:

- `http://127.0.0.1:8000/docs`
- `http://127.0.0.1:8000/redoc`

### Seeded accounts

The admin seeder creates these users (password for all: `12345678` — change them for anything beyond local development):

| Username        | Role          |
| --------------- | ------------- |
| `admin`         | Admin         |
| `cashier`       | Cashier       |
| `stockmanager`  | Stock Manager |

Login uses the **username** and password.

## How to run the frontend

Open another terminal in the `frontend` folder:

```bash
flutter pub get
flutter run
```

The frontend uses the API URL in `frontend/assets/.env`:

```text
API_URL=http://127.0.0.1:8000/
```

Make sure the backend is running before using the frontend. On the Android emulator, use `http://10.0.2.2:8000/` instead of `127.0.0.1` to reach the host machine.

## Tests

```bash
# Backend (from backend/, with .venv activated)
python -m pytest tests/

# Frontend (from frontend/)
flutter test
flutter analyze
```

## MCP configuration

The root `.mcp.json` configures:

- `dart` through `dart mcp-server`, with the working directory set to `frontend`.

The Dart server requires a Dart SDK that provides `dart mcp-server`. Run `flutter pub get` in `frontend` before using Dart/Flutter MCP tools.

## Notes

- Data is stored in MySQL; the schema is managed by Alembic migrations (`backend/alembic/`).
- The frontend starts with Khmer as the default locale.
- This project is intended for learning and continued development.