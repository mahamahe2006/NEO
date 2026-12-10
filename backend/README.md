# NEO AI PHP Backend

Pure PHP 8.2+ REST API backend for **NEO AI** using `PDO` (`pdo_mysql`) with zero external Composer dependencies.

## Folder Structure

```text
backend/
├── public/
│   ├── index.php        # Front controller, PSR-4 autoloader, headers, router dispatch
│   └── .htaccess        # Apache URL rewriting (optional for Apache/XAMPP hosting)
├── app/
│   ├── Config/          # Env.php, Database.php (PDO MySQL connection)
│   ├── Core/            # Router.php, Request.php, Response.php, HttpException.php
│   ├── Controllers/     # HealthController.php and future endpoint controllers
│   ├── Middleware/      # Future auth/request middleware
│   ├── Services/        # Future business and AI orchestration services
│   └── Models/          # Future PDO data models
├── routes/
│   └── api.php          # REST route definitions
├── storage/
│   └── logs/            # Log directory (log files ignored by Git)
├── .env.example         # Environment configuration template
└── .gitignore
```

## Quick Start (Windows / PHP Built-in Server)

1. Copy `.env.example` to `.env` inside `E:\NEO\backend\` and set your MySQL password/settings (do not commit `.env`).
2. Ensure MySQL Server 8.0 is running and `neo_ai_db` is created from `E:\NEO\database\schema.sql`.
3. Start the PHP built-in development server from `E:\NEO\backend`:

```powershell
cd E:\NEO\backend
php -S 0.0.0.0:5000 -t public
```

4. Test the endpoints:
   - `GET http://localhost:5000/` → `{"service":"NEO AI Backend","status":"running"}`
   - `GET http://localhost:5000/api/health` → `{"server":"healthy","database":"connected"}` (or HTTP `503` if MySQL is offline)
