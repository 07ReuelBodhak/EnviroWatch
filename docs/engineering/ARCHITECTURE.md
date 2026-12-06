# Architecture

Status: **PROPOSED FOR APPROVAL (`ARCH-001`)** — Reconciled against `docs/srs.pdf` (v1.0 baseline), `docs/engineering/DESIGN_TOKENS.md`, and user-approved decisions `D-006` through `D-009` (2026-12-06).

> **Scope & Priority:** Built for a **working, demonstrable 12-hour hackathon MVP** covering **all of India** (`D-006`), limited strictly to the **four essential MVP capabilities** (`FR-AUTH`, `FR-REPORT`, `FR-AI`, `FR-MAP`, `FR-CLUSTER`, `FR-RISK`, `FR-ALERT`, plus minimal offline draft/cache support). No product code or package installation occurs until this architecture is approved.

## 1. Four MVP Capabilities & Exclusions

1. **AI-powered environmental photo reporting** (`FR-REPORT-001..014`, `FR-AI-001..008`, `FR-AI-010`)
2. **Interactive geographical environmental risk map** (`FR-MAP-001..010`, `FR-MAP-011..012` P1 as feasible)
3. **Geographical incident clustering and hotspot detection** (`FR-CLUSTER-001..009`)
4. **Compound environmental health-risk assessment and community alerts** (`FR-RISK-001..009`, `FR-ALERT-001..005`, `FR-ALERT-007..008`)

**Explicit MVP Exclusions (`docs/srs.pdf` pp. 1–2, 21–22; `D-008`):**
- Rewards, points, tokens, cryptocurrency, or cash payouts (Stitch screen `24439f8004c64970aa68cc17ee17c497` is out of scope).
- Government/municipal portals or integrations, external sensor networks, satellite layers, crowd/population-density mapping, medical diagnosis/outbreak claims, social chat/marketplace, voice reporting, weather, and push notifications (`FR-ALERT-006` P1 deferred; in-app alert inbox only).
- Extra infrastructure: no Redis, Celery, Kafka, vector database, or microservices (`docs/srs.pdf` p. 21).

## 2. System Architecture (Modular Monolith)

```
+---------------------------+        HTTPS + Bearer JWT         +----------------------------------+
|  Flutter Android Client   | --------------------------------> |     FastAPI Modular Monolith     |
|  - Presentation (Stitch)  |                                   |  - api/ (v1 routers, Pydantic)   |
|  - Data/Repos + SQLite    |        Supabase Auth SDK          |  - core/ (config, JWKS/JWT auth) |
|  - flutter_map (OSM)      | <-------------------------------> |  - services/ (report, geo, risk, |
+---------------------------+                                   |    alert, storage)               |
                                                                |  - repositories/ (async SQL)     |
                                                                |  - ai/ (LangGraph + Groq)        |
                                                                +--------+---------------+---------+
                                                                         |               |
                                                    asyncpg / SQL        |               | HTTPS (server-only)
                                                                         v               v
                                                        +----------------------+   +------------------+
                                                        | Supabase PostgreSQL  |   | Groq Vision API  |
                                                        | + PostGIS + Storage  |   | (Llama 4 model)  |
                                                        +----------------------+   +------------------+
```

### Key Architectural Rules
- **India-wide dynamic data (`D-006`, `D-007`):** Zero hardcoded Pune coordinates, city boundaries, markers, counts, or risk assessments. Every map marker, cluster, hotspot, and risk assessment is queried from PostgreSQL/PostGIS and computed dynamically from real submitted reports.
- **Backend owns business logic & privacy:** FastAPI verifies Supabase JWTs (via JWKS `ES256`/`RS256` or configured `HS256` secret), derives `user_id` strictly from verified token claims, strips/generalizes exact GPS coordinates before returning public DTOs, and enforces ownership/authorization independently of Flutter.
- **Deterministic geo & risk rules:** PostGIS `ST_DWithin` (geography/metres, SRID 4326) with a GiST index finds candidate reports; deterministic Python rules evaluate cluster eligibility, relatedness, and operational priority (`low`, `moderate`, `high`, `insufficient_evidence`). Areas without sufficient qualifying reports are never labeled `low` (`D-007`).
- **AI boundary (`AI_WORKFLOW.md`):** LangGraph runs a deterministic state graph (`StateGraph`) calling Groq server-side. All model outputs are validated with Pydantic; LLMs never query the DB, alter permissions, choose unconstrained risk scores, publish alerts, or claim confirmed disease/outbreaks.
- **Client separation & offline resilience:** Flutter keeps presentation separate from repositories/SQLite local storage (`NFR-OFFLINE-001..003`). Drafts and pending uploads are stored locally in SQLite + app-private image files and use client-generated `idempotency_key`s so retries never create duplicate reports.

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
