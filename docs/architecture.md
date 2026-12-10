# NEO AI – System Architecture

## 1. High-Level Overview

NEO AI follows a clean, layered client–server architecture that keeps the mobile UI, backend business logic, persistent storage, and future AI orchestration strictly separated.

```text
Flutter Mobile Application (mobile_app/)
        |
        | REST API / HTTPS (JSON)
        v
PHP 8.2+ REST Backend (backend/)
        |
        |------------------------------|
        |                              |
        v                              v
MySQL Database (database/)      AI Integration Layer (ai/ - Future Phase)
  - User Accounts                 - AI Model Orchestration
  - Conversations                 - Agent Tools (allowlisted)
  - Messages                      - Voice Services
  - Preferences                   - Document Search / RAG
  - Memories
  - Agent Actions
```

---

## 2. Layer Responsibilities

### 2.1 Mobile Frontend (`mobile_app/`)
- Built with **Flutter (Dart)** using **Material 3**.
- Handles user interface, responsive layouts, local device permissions, and state management.
- Communicates exclusively with the PHP backend over REST APIs.
- **Security boundary:** Never stores database credentials, backend secrets, or AI provider API keys.

### 2.2 Backend API (`backend/`)
- Built with **Pure PHP 8.2+** (`public/index.php` front controller + `PDO` MySQL driver, plus `public/.htaccess` for optional Apache hosting).
- Organized into modular PSR-4 layers (`NeoAi\`) under `app/` and `routes/`:
  - `app/Config/` — `.env` loader (`Env.php`) and MySQL `PDO` connection setup (`Database.php` with prepared statements and `ATTR_EMULATE_PREPARES => false`).
  - `app/Core/` — Request parsing, JSON responses, HTTP exceptions, and routing (`Request.php`, `Response.php`, `HttpException.php`, `Router.php`).
  - `app/Controllers/` — Request handling and response formatting (`HealthController.php`).
  - `app/Middleware/`, `app/Services/`, `app/Models/` — Reserved for auth/validation middleware, business logic, and PDO data models.
  - `routes/api.php` — Centralized REST API route definitions.
  - `storage/logs/` — Runtime log directory.

### 2.3 Database (`database/`)
- **MySQL 8.0** (`neo_ai_db`) using the **InnoDB** engine and `utf8mb4_unicode_ci` character encoding.
- Schema defined in `database/schema.sql` with incremental migrations in `database/migrations/`.
- Stores persistent state across six core tables (`users`, `conversations`, `messages`, `user_preferences`, `user_memories`, `agent_actions`).
- Enforces referential integrity with foreign keys, unique constraints, indexes, and `BIGINT UNSIGNED` primary keys.

### 2.4 AI Workspace (`ai/`)
- Reserved for future phases:
  - `ai/prompts/` — Versioned system and task prompts.
  - `ai/datasets/` — Reference and test datasets.
  - `ai/evaluation/` — Quality and safety evaluation suites.
- **Safety boundary:** AI outputs will never execute arbitrary SQL; future agent actions will use strictly allowlisted tools and explicit user authorization for sensitive actions.

---

## 3. Phase 1 Scope

Phase 1 establishes the structural foundation, database schema, backend health endpoint (`GET /api/health`), and verified connectivity from Flutter running on an Android Emulator (`http://10.0.2.2:5000`) and a physical Android phone over local Wi-Fi. Authentication, chat, voice, and AI model integration are intentionally deferred to later phases.
