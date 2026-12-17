# NEO AI — Current System Architecture & Step-by-Step Workflow Documentation

> **Audience:** Engineering Team & Management Review  
> **Scope:** Exact **as-built** workflow of NEO AI across `mobile_app/`, `backend/`, `database/`, and `ai/` as currently implemented in the codebase.

---

## 1. Executive Summary (For Management)

**NEO AI** is a multilingual (English, Tamil, Tanglish, plus regional language support) personal AI assistant and Android task-automation system.

### Does NEO AI Currently Use an AI Agent?
**Yes — NEO AI uses a Guarded Hybrid Tool-Calling Agent**, intentionally designed for reliability and safety rather than unconstrained autonomous clicking:

| Aspect | How NEO AI Works Today |
|---|---|
| **Brain (LLM)** | Fine-tuned `Qwen/Qwen3-1.7B` + LoRA adapter (`NEO_multilingual_adapter (2)`) hosted via FastAPI on Kaggle GPU (`cloudflared` HTTPS tunnel). |
| **Agent Router & Policy Gate** | Pure PHP (`AgentAutomationService.php`) combines deterministic intent/follow-up detection with LLM tool-tag parsing (`[[ACTION:{...}]]` / `ui_action`). |
| **Safety & Audit** | Every sensitive action is logged in MySQL (`agent_actions`) and **blocked until the user taps `Approve & Run`** (`requires_approval = true`). |
| **Execution Hands** | Flutter + Kotlin Android native layer (`NeoActionHandler`, `MainActivity.kt`, `NeoAccessibilityService.kt`) executes Android Intents, Contact lookup/disambiguation, and cross-app UI automation. |
| **Offline LLM Resilience** | If the Kaggle GPU tunnel is offline, matched deterministic automation commands still execute directly without crashing. |

---

## 2. High-Level System Architecture

```mermaid
flowchart LR
    U["User (Voice / Text)"] --> M["Flutter App\n(mobile_app/)"]
    M -- "REST JSON\n(Bearer Token)" --> B["PHP 8.2+ Backend\n(backend/)"]
    B -- "PDO SQL" --> D[("MySQL 8.0\nneo_ai_db")]
    B -- "HTTPS POST\n(X-API-Key)" --> T["cloudflared Tunnel\n-> FastAPI (Kaggle GPU)"]
    T --> LLM["Qwen/Qwen3-1.7B\n+ Multilingual LoRA"]
    B -- "Allowlisted HTTPS" --> W["External Webhooks"]
    M -- "MethodChannel\nneo.ai/phone_automation" --> K["Android Native\nMainActivity.kt +\nNeoAccessibilityService.kt"]
    K --> Apps["Phone Apps\n(Dialer, Clock, Calendar,\nKeep, Meet, WhatsApp)"]
```

---

## 3. Detailed Step-by-Step Current Workflows

### Workflow A: End-to-End Chat, Voice & Automation Turn

This is the main runtime pipeline executed whenever a user types in Chat (`POST /api/chat`) or speaks in Voice Mode (`POST /api/agent/turn`).

```mermaid
sequenceDiagram
    autonumber
    participant User
    participant Flutter as Flutter (VoiceService / ChatNotifier)
    participant PHP as PHP (Controller + AgentAutomationService)
    participant AI as Kaggle FastAPI (Qwen3 + LoRA)
    participant DB as MySQL (neo_ai_db)
    participant Android as Android (NeoActionHandler / NeoAccessibilityService)

    User->>Flutter: Speaks or types command
    Flutter->>PHP: POST /api/chat or /api/agent/turn (message, history, language)
    PHP->>PHP: Normalize transcript & detect action + multi-turn follow-up
    PHP->>AI: POST /generate (grounded prompt + last 12 turns + X-API-Key)
    AI-->>PHP: Generated text (+ optional [[ACTION:{...}]] tag)
    PHP->>PHP: Validate action against allowlist & apply approval policy
    PHP->>DB: Save action to agent_actions & exchange to messages
    PHP-->>Flutter: JSON { reply, spoken_reply, detected_lang, action, requires_approval }
    Flutter->>User: Display reply + speak via TTS (and show NeoActionCard if action != null)
    alt requires_approval == false
        Flutter->>Android: Execute immediately (e.g., open URL/YouTube/Maps/in-app route)
    else requires_approval == true
        User->>Flutter: Tap "Approve & Run"
        Flutter->>Android: Contact lookup -> Disambiguate if >1 -> Intent / Accessibility steps
        Flutter->>PHP: POST /api/actions/status (approved, succeeded/failed)
        PHP->>DB: UPDATE agent_actions
    end
```

#### Exact Code Execution Steps (1 to 10)

1. **Step 1 — User Input Capture (`mobile_app/`)**
   - **Chat:** `ChatNotifier.sendTurn()` (`lib/features/chat/providers/chat_provider.dart`) attaches the active `conversation_id` and recent conversation `history`, then calls `ChatApiService.sendMessage()`.
   - **Voice:** `VoiceService.startListening()` (`lib/services/voice/voice_service.dart`) uses `speech_to_text` (`en_IN`, `ta_IN`, or `Auto`) to capture transcripts and sends the turn to `/api/agent/turn` or `/api/chat`.

2. **Step 2 — HTTP Routing & Optional User Auth (`backend/`)**
   - `public/index.php` dispatches through `routes/api.php` to `ChatController::sendMessage()` or `AgentController::processTurn()`.
   - If a `Bearer` token is present, `AuthService::authenticateToken()` resolves `user_id`; otherwise local single-user fallback is used for DB logging where configured.

3. **Step 3 — Transcript Cleanup & Intent Detection (`AgentAutomationService.php`)**
   - `normalizeVoiceTranscript()` removes wake prefixes (`hey neo`, `ok neo`, `please`) and corrects common speech-to-text misspellings (`chorme` -> `chrome`, `watsapp` -> `whatsapp`, `youtub` -> `youtube`).
   - `detectAction()` checks:
     1. **Single-turn patterns (`detectActionSingle()`):** English & Tanglish regex rules for Calendar/Keep (`PHONE_APP_AUTOMATION`), in-app navigation (`navigate_app`), reminders (`list_reminders`, `create_reminder`), alarms (`set_alarm`), webhooks (`trigger_webhook`), phone calls (`call_phone`), Google Meet + WhatsApp sharing (`gmeet_whatsapp_share`), Google Meet (`gmeet`), WhatsApp (`parseWhatsAppIntent`), SMS (`send_sms`), YouTube (`open_youtube`), Maps (`open_maps`), Google Search (`web_search`), Contacts/Apps (`open_phone_app`), and URLs (`open_url`).
     2. **Multi-turn follow-up resolution (`detectFollowUpAction()`):** If the current message is short (e.g., `"today 2:00 p.m."`, `"send it to Mahaa"`, `"say hello"`, `"Appa"`), PHP inspects up to the last 3 user turns / 2 assistant turns in `history` and merges them into a complete action.

4. **Step 4 — Grounded Prompt Construction & AI Call (`AiService.php`)**
   - `resolveLanguagePreference()` determines target language (`en-IN`, `ta-IN`, `ml-IN`, `te-IN`, `hi-IN`, or `tanglish`).
   - `buildModelPrompt()` builds a focused prompt:
     - If an action was already detected (e.g., `call_phone`, `list_reminders` with DB rows), it instructs Qwen3 to respond in 1–2 short spoken sentences matching that exact result.
     - If no action was matched yet, it instructs Qwen3 to optionally append `[[ACTION:{"name":"...","target":"..."}]]` if the user wants a supported tool action.
   - `AiService::generateAgentResult()` sends `POST {AI_SERVICE_URL}/generate` (with automatic fallback to `/api/agent/process` if `/generate` returns `404`) including `X-API-Key` and strict TLS verification via `CaBundle`.

5. **Step 5 — Kaggle FastAPI Model Inference (`ai/inference_service/`)**
   - `app/main.py` verifies `X-API-Key` via `hmac.compare_digest` and trims history to the last 12 messages.
   - `ModelManager.generate()` (`app/model_loader.py`) runs `Qwen/Qwen3-1.7B` + PEFT LoRA adapter (`NEO_multilingual_adapter (2)`) with `enable_thinking=False` and strips any `<think>...</think>` blocks.
   - **Fallback behavior:** If the Kaggle tunnel is offline (`HttpException`), `AgentAutomationService` falls back to `buildFallbackReply()` for any matched action instead of failing the turn.

6. **Step 6 — Action Extraction, Allowlist Validation & Policy Gate (`AgentAutomationService.php`)**
   - If no regex action was matched earlier, PHP checks `[[ACTION:{...}]]` via `buildActionFromModelTag()`, remote `ui_action` via `normalizeRemoteAction()`, or reply phrase inference via `inferActionFromAssistantReply()`.
   - Any non-`list_reminders` action processed through `processConversationTurn()` is assigned `requires_approval = true`, `approval_status = 'pending'`, `execution_status = 'queued'` (ensuring user confirmation on the card before execution when returned from backend), and inserted into MySQL `agent_actions` via `persistAction()`.
   - `toSpokenText()` strips markdown, JSON wrappers, and raw tags before returning `reply` and `spoken_reply`.

7. **Step 7 — Persistence in MySQL (`database/schema.sql`)**
   - `ConversationService::appendExchange()` (authenticated) or `persistConversationExchange()` stores the `user` and `assistant` rows in `conversations` and `messages`.

8. **Step 8 — Client Dispatch & Approval Gate (`AutomationService.dart`)**
   - `ChatNotifier` receives the response and speaks `spokenReply` via `VoiceService.playReplyAudio()`.
   - If `action.requiresApproval == false`, `AutomationService.executeAction()` runs immediately.
   - If `action.requiresApproval == true`, the UI displays `NeoActionCard` with **Approve & Run** / **Cancel** buttons; execution only runs after the user approves (`userApproved = true`).

9. **Step 9 — On-Device Execution (Contact Disambiguation -> Intents / Accessibility)**
   - **Contact Disambiguation (`NeoActionHandler.dart`):** For `call_phone`, `gmeet`, `gmeet_whatsapp_share`, and WhatsApp `send_sms`, `searchContacts()` queries Android Contacts (`flutter_contacts`).
     - `0` matches -> returns clear "not found" message.
     - `1` match -> resolves phone/email automatically.
     - `2+` matches -> pauses with `PendingContactSelection`, displays candidates in chat, and lets the user pick via tap or voice/text (`"1"`, `"second one"`, `"Maha clg"`, `"Cancel"`).
   - **Standard Intents (`NeoActionHandler.dart` / `MainActivity.kt`):**
     - `call_phone`: `android.intent.action.CALL` (`tel:<digits>`), falling back to Dialer if `CALL_PHONE` is denied.
     - `set_alarm`: `android.intent.action.SET_ALARM` (+ optional Accessibility tap on `Save`/`Done` for ColorOS Clock and return to NEO AI).
     - `PHONE_APP_AUTOMATION` (Calendar): `Intent.ACTION_INSERT` on `CalendarContract.Events.CONTENT_URI`.
     - `open_phone_app`: `MainActivity.launchInstalledApp()` resolves package name or app label via `PackageManager`.
     - `open_youtube`, `open_maps`, `web_search`, `open_url`, `send_sms`: `url_launcher` restricted to `https`, `http`, `tel`, `sms`, `mailto`.
   - **Cross-App Accessibility (`NeoAccessibilityService.kt` via `MethodChannel("neo.ai/phone_automation")`):**
     - Checks `isAccessibilityEnabled()`; if disabled, prompts user to open Android Accessibility Settings (`requiresAccessibilitySetup = true`).
     - Executes step arrays with retry loops (`attemptWithRetries`):
       - `OPEN_APP` -> launches target package
       - `WAIT_MS` -> bounded delay (`100ms`–`5000ms`)
       - `CLICK_TEXT` -> finds node by text / `contentDescription` and clicks nearest clickable parent
       - `INPUT_TEXT` -> finds `EditText` by hint/label/`viewIdResourceName` and sets text (`ACTION_SET_TEXT`), replacing `{captured}`
       - `CAPTURE_MEET_LINK` -> regex-captures `meet.google.com/xxx-xxxx-xxx` from screen into `{captured}`

10. **Step 10 — Status Sync & Server Webhooks (`POST /api/actions/status`)**
    - After execution (or rejection), Flutter calls `ChatApiService.updateActionStatus()` to update `approval_status` (`approved` / `rejected`) and `execution_status` (`succeeded` / `failed` / `cancelled`) in `agent_actions`.
    - For `trigger_webhook` with `approval_status = 'approved'`, `AgentAutomationService::executeAllowlistedWebhook()` verifies the URL is `https://`, non-localhost, and present in `AUTOMATION_WEBHOOK_ALLOWLIST`, then executes the server-side HTTPS POST.

---

### Workflow B: Kaggle Tunnel Registration (`POST /api/ai/tunnel`)

1. Kaggle Notebook runs `uvicorn` FastAPI on port `8000` + `cloudflared tunnel --url http://127.0.0.1:8000`.
2. User submits the generated `https://*.trycloudflare.com` URL via `NeoTunnelDialog` -> `POST /api/ai/tunnel`.
3. `AgentAutomationService::updateAiTunnelUrl()` validates the domain via `CaBundle::isAllowedTunnelUrl()` (`trycloudflare.com`, `loca.lt`, `ngrok-free.app`, `ngrok.io`, `localhost`, `127.0.0.1`), probes `GET {url}/health`, and persists `AI_SERVICE_URL` in `backend/.env`.

---

## 4. Supported Actions & Security Matrix

| Action Name | Trigger Examples | Execution Mechanism | Approval Required |
|---|---|---|---|
| `navigate_app` | *"open voice mode"*, *"go to history"* | Flutter GoRouter navigation | Auto-run (`false`) |
| `list_reminders` | *"show my reminders"* | PHP MySQL `SELECT` from `agent_actions` | Auto-run (`false`) |
| `open_youtube` | *"play ... on youtube"* | `url_launcher` search URL | Auto-run (`false`) |
| `open_maps` | *"navigate to ..."* | `url_launcher` Google Maps URL | Auto-run (`false`) |
| `web_search` / `open_url` | *"google ..."*, *"open github.com"* | `url_launcher` (`http`/`https`) | Auto-run (`false`) |
| `open_phone_app` | *"open whatsapp"*, *"open calculator"* | Android `PackageManager` launch / web fallback | Auto-run (`false`) / Gated on turn |
| `gmeet` | *"start google meet"* | Android Meet launch + optional Accessibility click | Gated on turn (`true`) |
| `create_reminder` | *"remind me to ..."* | Saved in `agent_actions` (+ Android Calendar if time/date) | `true` |
| `set_alarm` | *"set alarm 6:30 am"* | `SET_ALARM` Intent + optional Accessibility Save | `true` |
| `call_phone` | *"call Appa"*, *"call Maha"* | Contacts lookup + disambiguation + `ACTION_CALL` / Dialer | `true` |
| `send_sms` (SMS / WhatsApp) | *"send hi to Maha on whatsapp"* | Contacts lookup + `wa.me` / WhatsApp Accessibility auto-send | `true` |
| `gmeet_whatsapp_share` | *"create google meet and send to Maha"* | Accessibility: Meet -> `CAPTURE_MEET_LINK` -> WhatsApp -> Send | `true` |
| `PHONE_APP_AUTOMATION` | *"schedule meeting tomorrow 4 pm"* / *"save note in keep"* | Calendar `ACTION_INSERT` or Accessibility UI steps | `true` |
| `trigger_webhook` | *"run workflow <name>"* | Server-side PHP cURL POST to `AUTOMATION_WEBHOOK_ALLOWLIST` | `true` |

---

## 5. Architecture Layer Reference

| Layer | File / Module | Primary Responsibility |
|---|---|---|
| **Flutter State** | `mobile_app/lib/features/chat/providers/chat_provider.dart` | Manages conversations, messages, active model choice, and contact disambiguation state |
| **Flutter API** | `mobile_app/lib/services/api/chat_api_service.dart` | Calls `/api/chat`, `/api/agent/turn`, `/api/actions/status`, `/api/conversations` |
| **Flutter Voice** | `mobile_app/lib/services/voice/voice_service.dart` | Cross-platform STT (`speech_to_text`) and TTS (`flutter_tts` + base64 audio) |
| **Flutter Automation** | `mobile_app/lib/services/automation/automation_service.dart` | Routes approved actions to Intents, URLs, Accessibility, or backend webhooks |
| **Flutter Contacts/Intents** | `mobile_app/lib/services/neo_action_handler.dart` | Parses JSON/`[[ACTION:...]]`, searches Contacts, handles multi-match disambiguation |
| **Android Bridge** | `mobile_app/android/.../MainActivity.kt` | Exposes `neo.ai/phone_automation` MethodChannel (`openApp`, `openCalendarEvent`, `runAutomation`, etc.) |
| **Android Accessibility** | `mobile_app/android/.../NeoAccessibilityService.kt` | Traverses `AccessibilityNodeInfo` tree to click text, input text, and capture Meet links |
| **PHP Routing & Auth** | `backend/routes/api.php`, `backend/app/Controllers/*` | REST endpoints and Bearer token authentication |
| **PHP Automation Core** | `backend/app/Services/AgentAutomationService.php` | Intent parser, follow-up resolver, prompt builder, DB audit, webhook executor |
| **PHP AI Client** | `backend/app/Services/AiService.php`, `CaBundle.php` | HTTPS cURL client to Kaggle FastAPI with Mozilla CA verification |
| **MySQL Schema** | `database/schema.sql` | 7 tables: `users`, `password_resets`, `conversations`, `messages`, `user_preferences`, `user_memories`, `agent_actions` |
| **AI Service** | `ai/inference_service/app/main.py`, `model_loader.py` | FastAPI server serving `Qwen/Qwen3-1.7B` + LoRA adapter (`enable_thinking=False`) |

---

## 6. AI Agents: Current Implementation vs. Multi-Agent Expansion

- **Current State (Live):** Single-turn **Hybrid Tool-Calling Agent** — deterministic PHP rules + Qwen3 LoRA + human-in-the-loop approval + scripted Android Accessibility steps.
- **Workable Future Agent Upgrades (Built on This Same Architecture):**
  1. **Screen-Aware UI Agent (ReAct Loop):** Expose a sanitized `getScreenSnapshot()` in `NeoAccessibilityService.kt` (excluding `isPassword` / banking screens) so an LLM agent can dynamically adapt when OEM UIs differ.
  2. **Memory Agent:** Populate and query the existing `user_memories` and `user_preferences` tables in MySQL to personalize contacts, routines, and language.
  3. **Planner Agent:** Break multi-step goals into allowlisted tool plans presented as a single approval card before execution.

---

## 7. Running Locally (Windows & Chrome Web Note)

- **PHP Backend:** `cd backend` -> `php -S 0.0.0.0:5000 -t public`
- **Android Emulator:** `cd mobile_app` -> `flutter run` (targets `http://10.0.2.2:5000`)
- **Chrome Web (Offline / Restricted `gstatic.com` Fix):**  
  By default, `flutter run -d chrome` fetches `canvaskit.js` from `https://www.gstatic.com/flutter-canvaskit/...` and fonts from `https://fonts.gstatic.com/...`. If `gstatic.com` is blocked or offline, run with local CanvasKit bundled:
  ```powershell
  cd mobile_app
  flutter run -d chrome --no-web-resources-cdn
  ```
