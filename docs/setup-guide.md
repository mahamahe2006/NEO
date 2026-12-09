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
- `backend/` — PHP 8.2+ REST backend
- `database/` — MySQL schema files
- `ai/` — Prompts, datasets, and evaluation assets
- `docs/` — Documentation

---

## 3. Phase 1 Setup Overview

> **Note:** During Phase 1, components are initialized sequentially:
> 1. Project folders and documentation (`README.md`, `docs/`, `.gitignore`)
> 2. Flutter application inside `mobile_app/`
> 3. PHP 8.2+ REST backend inside `backend/` (`php -S 0.0.0.0:5000 -t public`)
> 4. MySQL database (`neo_ai_db`) from `database/schema.sql`
> 5. Backend `.env` configuration and `GET /api/health` verification
> 6. Android Emulator and physical Android phone connectivity verification

Detailed run commands for the backend, database, and Flutter app will be verified and updated here as each step in Phase 1 is completed.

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
