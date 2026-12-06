# Architecture

Status: **REVISED FOR `D-014` APPROVAL (2026-12-06)** — Reconciled against `docs/srs.pdf` (v1.0 baseline), `docs/engineering/DESIGN_TOKENS.md`, and Decisions `D-006` through `D-014`.

> **Core Experience (`D-014`):** `REPORT -> AI SCREENING -> VERIFICATION -> RISK MAPPING -> NGO APPROVAL -> COMMUNITY CLEANUP -> VERIFIED COMPENSATION -> RESOLUTION TRACKING`. Covers **all of India** (`D-006`) with zero hardcoded data (`D-007`).

## 1. Revised MVP Capabilities & Exclusions

1. **AI-powered photo capture, deduplication & reportability screening** (`reportable`, `not_reportable`, `uncertain`; `visually_suspected_hazardous` without toxicity claims)
2. **Human/NGO hazard verification & India-wide geographical environmental risk map** (`flutter_map` + OSM, excluding `not_reportable` & unverified `uncertain` items from active risk)
3. **Deterministic incident clustering, compound risk rules & in-app community alerts**
4. **NGO-managed community cleanups, independent funding approval, verified role/shift compensation & fresh-evidence resolution tracking**

**Explicit Exclusions (`D-008`, `D-014`):**
- **Zero reporting rewards:** No cash, points, tokens, or payment per photo, kilogram, bag, or report. No user wallet.
- Government/municipal portals, external sensor networks, satellite layers, medical diagnosis/toxicity confirmation claims, social chat, and push notifications.
- Extra infrastructure: no Redis, Celery, Kafka, vector database, or microservices.

## 2. System Architecture (Modular Monolith)

```
+---------------------------+        HTTPS + Bearer JWT         +----------------------------------+
|  Flutter Android Client   | --------------------------------> |     FastAPI Modular Monolith     |
|  - Auth & Profile         |                                   |  - api/v1 (reports, map, alerts, |
|  - Camera + SQLite Drafts |        Supabase Auth SDK          |    verifications, cleanups, NGOs)|
|  - flutter_map (OSM)      | <-------------------------------> |  - core/ (config, JWKS/JWT, RBAC)|
|  - Cleanups & NGO Review  |                                   |  - services/ (geo, cluster, risk,|
+---------------------------+                                   |    alert, storage, cleanup)      |
                                                                |  - ai/ (Sanitizer, Hash, LangGraph)|
                                                                +--------+---------------+---------+
                                                                         |               |
                                                    asyncpg / SQL        |               | HTTPS (server-only)
                                                                         v               v
                                                        +----------------------+   +------------------+
                                                        | Supabase PostgreSQL  |   | Groq Vision API  |
                                                        | + PostGIS + Storage  |   | (qwen3.8-27b)    |
                                                        +----------------------+   +------------------+
```

### Key Architectural Rules
- **India-wide dynamic data (`D-006`, `D-007`):** Zero hardcoded Pune coordinates, markers, NGOs, budgets, or risk assessments.
- **Backend owns business logic, privacy & anti-abuse:** FastAPI derives `user_id` strictly from verified Supabase JWTs, strips EXIF/GPS and generalizes `location_public` (`200m` grid), enforces `not_reportable`/`uncertain` gating, and enforces NGO/reviewer authorization + self-approval/reporter-payout bans in both FastAPI and PostgreSQL constraints.
- **Deterministic geo, risk & remediation separation:** Cleanup projects never count as environmental risk; completing a cleanup updates `remediation_status` and requires fresh evidence before changing risk priority.
- **Single-call AI boundary (`AI_WORKFLOW.md`):** Pre-AI layered fingerprinting runs before Groq; `qwen/qwen3.8-27b` runs at most once per accepted non-duplicate image; LLMs never confirm toxicity/disease, query DB, or approve funding.

## 3. Flutter & Backend Module Layout

### Backend (`backend/` — Python 3.14 + FastAPI)
- `app/core/` — Pydantic `BaseSettings` (centralized clustering/risk thresholds, DB, Supabase, Groq config), JWT verification, structured logging (secrets/GPS redacted), stable error handlers.
- `app/api/v1/` — Thin routers (`/health`, `/reports`, `/map`, `/hotspots`, `/alerts`, `/profile`) delegating to services.
- `app/schemas/` — Versioned Pydantic request/response and AI contracts.
- `app/services/` — `report_service`, `storage_service`, `clustering_service`, `risk_service`, `alert_service`, `map_service`, `geo_privacy`.
- `app/repositories/` — Parameterized async PostgreSQL/PostGIS queries (`asyncpg`).
- `app/ai/` — LangGraph workflow, Groq vision provider adapter, prompt/schema versions.
- `supabase/migrations/` — Version-controlled SQL migrations (source of truth for schema, GiST indexes, and RLS).

### Flutter (`app/` — Flutter 3.47.3 / Dart 3.13.3)
- `lib/core/` — Theme tokens from `DESIGN_TOKENS.md`, `go_router` routes, config, HTTP client, SQLite helper.
- `lib/features/auth/` — Email/password + Google OAuth (`supabase_flutter`), username onboarding.
- `lib/features/report/` — Camera/gallery capture, pre-upload validation, contextual location permission + manual approximate fallback, offline draft queue, AI review/edit screen (`377d18a0eec640c899dd2f4ec1b2775f`).
- `lib/features/map/` — `flutter_map` interactive map with `userAgentPackageName`, tile caching, OSM attribution, category/priority/time-window filters, stale/offline banner, report & hotspot detail sheets.
- `lib/features/alerts/` — In-app alert inbox and alert preference controls.

## 4. Candidate Dependencies (Approval Deferred to Implementation)

Do not install packages until the relevant implementation task is approved:
- **Backend:** `fastapi`, `uvicorn`, `pydantic`, `pydantic-settings`, `asyncpg`, `PyJWT` (with `cryptography` for JWKS), `groq`, `langgraph`, `Pillow`, `pytest`, `httpx`.
- **Flutter:** `supabase_flutter`, `go_router`, `flutter_map`, `latlong2`, `geolocator`, `image_picker`, `sqflite`, `http` (single HTTP client), `provider` (if needed for DI/state).

## 5. Unresolved Technical Decisions (To Confirm Before Dependent Tasks)

| ID | Decision Needed | Impacted Stage |
|---|---|---|
| `TD-001` | Exact Supabase project JWT algorithm (`ES256`/`RS256` JWKS vs legacy `HS256`) and Google OAuth Android redirect URI | Auth integration |
| `TD-002` | Exact Groq vision model ID (`meta-llama/llama-4-scout-17b-16e-instruct` vs `meta-llama/llama-4-maverick-17b-128e-instruct`) and `strict: true` vs Pydantic fallback verification with live `GROQ_API_KEY` | AI workflow |
| `TD-003` | Public coordinate generalization method & precision (e.g., snapped grid / randomized offset within a radius) to prevent exact GPS recovery | Geo privacy / Map API |
| `TD-004` | Minimum supported Android SDK version (e.g., API 24+) and exact Android application ID for `flutter_map` `userAgentPackageName` | Flutter scaffold |
| `TD-005` | Initial configurable clustering/risk thresholds (SRS starting values: `100 m`, `48 h`, `>= 3` reports from `>= 2` distinct users) and max upload size (e.g., `5 MB`–`10 MB`) | Clustering & Report config |
| `TD-006` | Deferral confirmation for P1 items (`FR-AUTH-010` account deletion, `FR-AI-009` hash cache, `FR-MAP-011/012` offline/current-location polish) vs 12-hour hackathon cut | Task planning |
