# NEO AI – Windows Setup Guide

This guide covers the Windows environment prerequisites and step-by-step setup workflow for **NEO AI**.

---

## 1. Software Requirements (Windows)

Ensure the following tools are installed on your Windows machine:

- **Git** (`2.x+`)
- **PHP** (`8.2+` with `pdo_mysql` extension enabled)
- **Flutter SDK** (`3.x` stable) and **Dart SDK**
- **Android Studio / Android SDK** (with Platform Tools / `adb` and an Android Virtual Device for emulator testing)
- **MySQL Server 8.0**

---

## 2. Project Workspace

The project root is located at:

```text
E:\NEO
```

Directory layout:
- `mobile_app/` — Flutter mobile project
- `backend/` — PHP 8.2+ REST backend (`public/`, `app/`, `routes/`, `storage/`)
- `database/` — MySQL schema (`schema.sql`) and `migrations/`
- `ai/` — Prompts, datasets, models, and evaluation assets
- `docs/` — Documentation

---

## 3. Windows Startup & Database Setup

### A. MySQL 8.0 Database Setup

1. Ensure your MySQL Server 8.0 Windows service is running.
2. Create the `neo_ai_db` database and tables using `E:\NEO\database\schema.sql`:

```powershell
& "C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe" -u root -p < E:\NEO\database\schema.sql
```

*(If `mysql` is already on your `PATH`, you can run `mysql -u root -p < E:\NEO\database\schema.sql`.)*

### B. PHP Backend Startup

1. Create `E:\NEO\backend\.env` from `.env.example` and enter your local MySQL credentials:

```powershell
Copy-Item E:\NEO\backend\.env.example E:\NEO\backend\.env
```

2. Start PHP's built-in development server from `E:\NEO\backend`:

```powershell
cd E:\NEO\backend
php -S 0.0.0.0:5000 -t public
```

3. Verify in PowerShell or browser:
   - `http://localhost:5000/` → `{"service":"NEO AI Backend","status":"running"}`
   - `http://localhost:5000/api/health` → `{"server":"healthy","database":"connected"}`

### C. Flutter Mobile App Startup

**1. Android Emulator (uses default `http://10.0.2.2:5000`):**

```powershell
cd E:\NEO\mobile_app
flutter pub get
flutter run
```

**2. Physical Android Phone (same Wi-Fi network as your Windows PC):**

1. Find your Windows Wi-Fi IPv4 address with `ipconfig` (for example, `10.143.160.219`).
2. Start the PHP server bound to all interfaces (`0.0.0.0:5000`):
   ```powershell
   cd E:\NEO\backend
   php -S 0.0.0.0:5000 -t public
   ```
3. Launch Flutter pointing to your LAN IPv4 (or update the URL inside **Settings → Backend Server URL**):
   ```powershell
   cd E:\NEO\mobile_app
   flutter run --dart-define=NEO_API_BASE_URL=http://<YOUR_LAN_IPV4>:5000
   ```

---

## 4. Common Windows Notes & Troubleshooting

1. **Android Emulator vs. Physical Phone URL:**
   - **Android Emulator** reaches your Windows `localhost` using `http://10.0.2.2:<PORT>`.
   - **Physical Android Phone** must be on the same Wi-Fi network as your Windows PC and connect to your PC's local IPv4 address (check with `ipconfig` in PowerShell or Command Prompt).
2. **Tools not recognized in terminal (`adb`, `emulator`, `mysql`):**
   - If these commands are not on your Windows `PATH`, run them via their full paths (for example, `C:\Users\<User>\AppData\Local\Android\Sdk\platform-tools\adb.exe` or `C:\Program Files\MySQL\MySQL Server 8.0\bin\mysql.exe`).
3. **Windows Firewall on Physical Device Testing:**
   - If your phone cannot reach the backend port on your PC, allow inbound TCP traffic for PHP (`php.exe`) or the configured backend port on your private Wi-Fi network in Windows Defender Firewall.
4. **Proxy / SSL Errors with Flutter (`pub.dev` / `gradle`):**
   - If `flutter doctor` reports `HTTP_PROXY` or TLS handshake errors, verify your system proxy settings or institutional/antivirus HTTPS certificate configuration before running package downloads.
