# NEO AI

**Your Personal AI Assistant**

NEO AI is an All-in-One Personal AI Agent mobile application designed to help individuals with everyday tasks, personal assistance, business support, productivity, information retrieval, problem solving, voice conversations, and intelligent automation.

---

## Technology Stack

| Layer | Technology |
|---|---|
| **Mobile Frontend** | Flutter (Dart, Material 3) |
| **Backend API** | Node.js + Express.js (REST API) |
| **Database** | MySQL 8.0 (`mysql2`) |
| **Development Environment** | Windows 11, Google Antigravity |
| **Testing Targets** | Android Emulator & Physical Android Phone |

---

## Folder Structure

```text
E:\NEO
├── mobile_app/          # Flutter mobile application (initialized in Step 3)
├── backend/             # Node.js + Express REST API server (initialized in Step 4)
├── database/            # MySQL schema and database scripts (created in Step 5)
├── ai/                  # Future AI agent assets
│   ├── prompts/         # System and task prompt templates
│   ├── datasets/        # Structured evaluation / reference datasets
│   └── evaluation/      # Prompt and agent evaluation scripts
├── docs/                # Architecture and setup documentation
│   ├── architecture.md  # High-level system architecture
│   └── setup-guide.md   # Windows beginner setup guide
├── .gitignore           # Git exclusion rules
└── README.md            # Project overview and quick reference
```

---

## Phase 1 Development Overview

Phase 1 focuses on clean project initialization, architecture, database schema design, backend health checks, and verified mobile-to-backend connectivity before building AI features in later phases:

1. **Workspace Inspection** — Verify local tools (`Flutter`, `Dart`, `Node.js`, `npm`, `Git`, `Android SDK`, `ADB`, `MySQL`).
2. **Project Structure** — Create clean directory layout, `.gitignore`, and foundational documentation. *(Current step)*
3. **Flutter Initialization** — Create the `neo_ai` Material 3 app structure inside `mobile_app/`.
4. **Node.js Backend Initialization** — Set up Express, security middleware (`helmet`, `cors`), and modular backend folders inside `backend/`.
5. **MySQL Schema Design** — Define `neo_ai_db` tables inside `database/schema.sql`.
6. **Database Connection** — Configure `mysql2/promise` connection pooling using `.env` variables.
7. **Health API** — Implement `GET /` and `GET /api/health` checking server and MySQL readiness.
8. **Flutter-Backend Integration** — Connect `mobile_app/` to `backend/` health endpoints for both emulator (`10.0.2.2`) and physical phone (LAN IP).
9. **Android Testing** — Verify live communication on Android Emulator and physical Android device.
10. **Documentation & Verification** — Finalize guides and verify all Phase 1 checks pass.

---

## Documentation

- [System Architecture](docs/architecture.md)
- [Windows Setup Guide](docs/setup-guide.md)
