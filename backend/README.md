# Backend Project

FastAPI-based backend application.

## Prerequisites

- Python 3.8 or higher
- pip (Python package manager)

## Installation & Setup

### 1. Clone the Repository
```bash
git clone <repository-url>
cd backend
```

### 2. Create a Virtual Environment
```bash
# On Windows
python -m venv .venv

# Activate virtual environment
.venv\Scripts\activate
```

### 3. Install Dependencies
```bash
pip install -r requirements.txt
```

## Low-stock Telegram alerts

Set `TELEGRAM_BOT_TOKEN` and `TELEGRAM_CHAT_ID` in `backend/.env` and restart
the backend. The bot needs permission to send messages to that chat.
The backend uses the signed-in user's low-stock warning level and sums each
product's quantity across warehouses. It sends an alert after a stock change
first puts the total at or below the warning level, including an initial low
stock entry. Restocking above the warning level enables the next alert.

## Running the Project

### Start the Development Server
```bash
uvicorn main:app --reload
```

This will start the server at `http://localhost:8000`

**Options:**
- `--reload`: Enable auto-restart on code changes (development only)
- `--host 0.0.0.0`: Make server accessible from other machines
- `--port 8000`: Specify port (default is 8000)

### Access the API
- **Main API**: http://localhost:8000
- **Swagger UI (Interactive Docs)**: http://localhost:8000/docs
- **ReDoc (API Documentation)**: http://localhost:8000/redoc

## Project Structure

```
backend/
├── main.py              # Main application entry point
├── requirements.txt     # Python dependencies
└── README.md            # This file
```

## Key Dependencies

- **FastAPI**: Modern web framework for building APIs
- **Uvicorn**: ASGI web server
- **Pydantic**: Data validation using Python type annotations
- **Starlette**: Lightweight ASGI framework (used by FastAPI)

## Troubleshooting

### Virtual Environment Issues
If you encounter issues with the virtual environment, try recreating it:
```bash
rm -r .venv  # or rmdir /s .venv on Windows
python -m venv .venv
.venv\Scripts\activate
pip install -r requirements.txt
```

### Port Already in Use
If port is already in use:
```bash
uvicorn main:app --port portnumber --reload
```

## Additional Resources

- [FastAPI Documentation](https://fastapi.tiangolo.com/)
- [Uvicorn Documentation](https://www.uvicorn.org/)
- [Pydantic Documentation](https://docs.pydantic.dev/)


## run migrate backend database
## create migrate

alembic revision --autogenerate -m "create table"

## commit migrate
alembic upgrade head

## Seed database
Run after `alembic upgrade head`:

### Activate virtual environment first!!!

Run the default-data seeder **first** — the admin seeder needs the system
configuration it creates.

For Data

```powershell
python -m app.seeders.create_default_data
```

For Admin user

```powershell
python -m app.seeders.create_admin_user
```


Seeders skip records that already have the same name or email.
