# NEO AI – System Architecture

## 1. High-Level Overview

NEO AI follows a clean, layered client–server architecture that keeps the mobile UI, backend business logic, persistent storage, and future AI orchestration strictly separated.

```text
Flutter Mobile Application (mobile_app/)
        |
        | REST API / HTTPS (JSON)
        v
Node.js + Express Backend (backend/)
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
- Communicates exclusively with the Node.js backend over REST APIs.
- **Security boundary:** Never stores database credentials, backend secrets, or AI provider API keys.

### 2.2 Backend API (`backend/`)
- Built with **Node.js** and **Express.js**.
- Organized into modular layers:
  - `config/` — Environment and MySQL connection pool configuration.
  - `routes/` — HTTP route definitions.
  - `controllers/` — Request parsing and response formatting.
  - `validators/` — Input validation before business logic runs.
  - `services/` — Application and future AI orchestration logic.
  - `repositories/` — Parameterized SQL data access layer.
  - `middleware/` — Security (`helmet`, `cors`), auth (future phase), and centralized error handling.
  - `utils/` — Shared helper utilities.

### 2.3 Database (`database/`)
- **MySQL 8.0** using the **InnoDB** engine and `utf8mb4` character encoding.
- Stores persistent state across six core tables (`users`, `conversations`, `messages`, `user_preferences`, `user_memories`, `agent_actions`).
- Enforces referential integrity with foreign keys, unique constraints, and `BIGINT` primary keys.

### 2.4 AI Workspace (`ai/`)
- Reserved for future phases:
  - `ai/prompts/` — Versioned system and task prompts.
  - `ai/datasets/` — Reference and test datasets.
  - `ai/evaluation/` — Quality and safety evaluation suites.
- **Safety boundary:** AI outputs will never execute arbitrary SQL; future agent actions will use strictly allowlisted tools and explicit user authorization for sensitive actions.

---

## 3. Phase 1 Scope

Phase 1 establishes the structural foundation, database schema, backend health endpoint (`GET /api/health`), and verified connectivity from Flutter running on an Android Emulator (`http://10.0.2.2:5000`) and a physical Android phone over local Wi-Fi. Authentication, chat, voice, and AI model integration are intentionally deferred to later phases.
