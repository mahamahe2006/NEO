# NEO AI PHP Backend

Pure PHP 8.2+ REST API backend for **NEO AI** using `PDO` (`pdo_mysql`) with zero external Composer dependencies.

## Quick Start (Windows / Built-in PHP Server)

1. Copy `.env.example` to `.env` and update your MySQL credentials if needed.
2. Start the server from the `backend/` folder:

```powershell
php -S 0.0.0.0:5000 -t public
```

3. Test the endpoints:
   - `GET http://localhost:5000/` -> `{"service":"NEO AI Backend","status":"running"}`
   - `GET http://localhost:5000/api/health` -> `{"server":"healthy","database":"connected"}` (or `503` if MySQL is offline)
