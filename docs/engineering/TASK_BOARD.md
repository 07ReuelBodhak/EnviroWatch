# Task Board

## Bootstrap & Readiness Tasks

| ID | Title | Owner | Status | Dependency / evidence |
|---|---|---|---|---|
| BOOT-001 | Provide and analyze SRS baseline with related approved decisions | Project Orchestrator | SELF_TESTED | docs/srs.pdf reviewed; separate traceability analysis completed; source unchanged |
| BOOT-002 / TASK-001 | Retrieve approved Stitch project/screen assets and populate DESIGN_TOKENS.md | Project Orchestrator | APPROVED | Live `stitch` MCP retrieval completed (`2444970936281180847`, `377d18a0eec640c899dd2f4ec1b2775f`); HTML/PNG/JSON saved in `.stitch/source/`; tokens in `DESIGN_TOKENS.md`; decisions D-006..D-009 recorded; QA PASS; User APPROVED |
| BOOT-003 | Verify Antigravity agent discovery and effort dispatch | Project Orchestrator | SELF_TESTED | Eight agent definitions present; primary discovery and fixed model/effort preview mappings checked; native implementation subagent effort remains unverified |
| BOOT-004 | Establish effort selection for native child agents and UI sessions | Project Orchestrator | BLOCKED | Orchestrator delegation configured; installed native invoke_subagent still has no verified per-child LOW effort control |
| BOOT-005 | Configure least-privilege tools for each custom agent | Project Orchestrator | SELF_TESTED | All eight agent frontmatter files now declare role-specific tools; agy agents lists them; live tool invocation remains unverified |
| BOOT-006 | Configure Git ignores for local secrets and generated artifacts | Project Orchestrator | SELF_TESTED | `.env` and populated `.env.example` ignored; local renders and bootstrap report ignored; no files staged, committed, or pushed |
| BOOT-007 | Adopt Ponytail coding skill for minimal complete implementations | Project Orchestrator | SELF_TESTED | Adapted skill and MIT license added; referenced by orchestrator and four implementation specialists; no comparative benchmark run |

## Upcoming Planned Work (Pending Approval)

| ID | Title | Owner | Status | Dependency / evidence |
|---|---|---|---|---|
| ARCH-001 | Draft and reconcile MVP Architecture, Data Model, API Contracts, and AI Workflow | Project Orchestrator | APPROVED | Drafted ARCHITECTURE.md, DATA_MODEL.md, API_CONTRACTS.md, AI_WORKFLOW.md; QA PASS; User APPROVED (2026-12-06) |
| TASK-002 | FastAPI modular-monolith scaffold, centralized config, JWT auth boundary & `/api/v1/health` | fastapi-backend | APPROVED | Implemented in `backend/`; 11/11 pytest tests passed; QA PASS; User APPROVED (2026-12-06) |
| TASK-003 | Database Foundation: PostgreSQL/PostGIS migrations, RLS, and `asyncpg` connectivity | database-engineer / fastapi-backend | APPROVED | Migrations, RLS, `db.py`, and health readiness implemented; 15/15 pytest tests passed; QA PASS; User APPROVED (2026-12-06) |
| TASK-004 | Deterministic Geo-Privacy, Clustering, Risk-Priority & Alert Rules + `0003` Migration | database-engineer / fastapi-backend | APPROVED | `0003` migration + services + tests implemented; 42/42 pytest tests passed; QA PASS; security review PASS; User APPROVED (2026-12-06) |
| TASK-005 | Backend AI Workflow (`qwen/qwen3.8-27b` + LangGraph), Image Deduplication/Storage & `/api/v1` End-to-End Endpoints | database-engineer / ai-workflow / fastapi-backend | APPROVED | `0004` migration, `backend/app/ai/`, `storage_service.py`, `report_repository.py`, & `/api/v1` routes implemented; 66/66 pytest passed; QA PASS; security review PASS; User APPROVED (2026-12-06) |
| TASK-006 | Flutter App Shell, Theme, Email/Password Auth & Profile (Google OAuth deferred) | flutter-frontend / fastapi-backend | APPROVED | Live DB `/api/v1/health` (`200 ok`), `flutter analyze` clean, & `17/17` Flutter tests passed; User APPROVED (2026-12-06) |
| TASK-007 | Flutter Camera-Only Photo Reporting, Offline Drafts & Stitch AI Analysis Results Screen | flutter-frontend | APPROVED | `pytest` (68), `flutter analyze`, & `flutter test` (27) passed; QA PASS; security review PASS; User proceeded to TASK-008 (2026-12-06) |
| TASK-008 | India-Wide Interactive Environmental Risk Map (`flutter_map`) & In-App Alerts Inbox | flutter-frontend / fastapi-backend | HUMAN_REVIEW | Implemented `GET /api/v1/alerts/preferences`, `flutter_map` India-wide risk map, `HotspotDetailSheet`, & `AlertsTabScreen`; `pytest` (68), `flutter analyze`, & `flutter test` (42) passed; QA criteria PASS + security review PASS |

No product feature implementation (Flutter, FastAPI, database, AI) begins until architecture/contracts are approved and pre-implementation `risk-reviewer` checks complete.

Allowed statuses: PLANNED, READY, IN_PROGRESS, SELF_TESTED, QA_REVIEW, HUMAN_REVIEW, CHANGES_REQUESTED, APPROVED, BLOCKED.






