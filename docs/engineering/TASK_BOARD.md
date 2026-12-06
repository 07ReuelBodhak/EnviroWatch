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
| TASK-008 | India-Wide Interactive Environmental Risk Map (`flutter_map`) & In-App Alerts Inbox | flutter-frontend / fastapi-backend | APPROVED | `GET /api/v1/alerts/preferences`, `flutter_map` India-wide risk map, `HotspotDetailSheet`, & `AlertsTabScreen`; `pytest` (68) & `flutter test` (42) passed; QA PASS + security review PASS (2026-12-06) |
| TASK-009 | `0005` Migration, AI Reportability Screening (`qwen/qwen3.8-27b` v2) & Map/Cluster Gating (`D-014`) | database-engineer / ai-workflow / fastapi-backend | APPROVED | `0005` migration, AI V2 schemas/guardrails, gating, & map predicates implemented; 79/79 pytest passed; QA PASS (2026-12-06) |
| TASK-010 | Backend NGO Verification, Cleanup Projects, Independent Funding Approval & Resolution Tracking (`D-014`) | fastapi-backend | APPROVED | Implemented `/reports/{id}/verify` & `/cleanups/*` with anti-abuse enforcement; 82/82 pytest passed; QA PASS (2026-12-06) |
| TASK-011 | Flutter Reportability Screening, Confidence/Severity Split & Map Remediation Status UI (`D-014`) | flutter-frontend | APPROVED | Updated `ApiClient`, `AiAnalysisReviewScreen`, `ReportTabScreen`, & `HotspotDetailSheet`; `flutter analyze` clean, 46/46 tests passed; QA PASS (2026-12-06) |
| TASK-012 | Flutter Community Cleanup Opportunities & NGO Action Flows + Full Integration QA (`D-014`) | flutter-frontend | APPROVED | Implemented `mobile/lib/features/cleanups/`, 5-tab shell, & hotspot->cleanup wiring; `pytest` (82/82), `flutter analyze`, & `flutter test` (53/53) passed; QA + security review PASS; `0005` applied live (2026-12-06) |
| TASK-013 | `0006` Migration, Backend Badge Engine, No-Show/Appeal Restrictions & Account Deletion (`D-015`) | database-engineer / fastapi-backend | APPROVED | `0006` migration, `badge_service.py`, `restriction_service.py`, avatar/dashboard/deletion/moderation APIs implemented; 91/91 pytest passed; QA PASS (2026-12-06) |
| TASK-014 | Backend Functional Tests for Badges, No-Show Restrictions, API Auth & Profile Deletion (`D-015`) | fastapi-backend | APPROVED | Implemented `test_badges_restrictions_profile.py` covering all badge, no-show, restriction, and deletion scenarios; 91/91 pytest passed; QA PASS (2026-12-06) |
| TASK-015 | Flutter Profile Dashboard, Avatar Upload/Crop, Badges, Restriction Banner & Delete Account (`D-015`) | flutter-frontend | QA_REVIEW | Implemented Profile Dashboard, avatar gallery/camera preview, My Reports, NGO History, Badges, restriction banner/disabling, & Delete Account; `flutter analyze` clean, 57/57 tests passed; running QA & security review |
| SUB-001 | Hackathon Submission Prep: README, Render Config, Map Fixes & Isolated Demo Mode | Project Orchestrator | SELF_TESTED | Updated `README.md`, added `render.yaml` & `.python-version`, added `ALLOWED_CORS_ORIGINS`, fixed map zoom/location/error separation/report detail/risk legend, added isolated `DEMO_MODE` (`3` demo users, `2` `DEMO` NGOs, `3` CC-attributed images); backend compile + targeted pytest passed; Flutter CLI validation intentionally skipped |

No product feature implementation (Flutter, FastAPI, database, AI) begins until architecture/contracts are approved and pre-implementation `risk-reviewer` checks complete.

Allowed statuses: PLANNED, READY, IN_PROGRESS, SELF_TESTED, QA_REVIEW, HUMAN_REVIEW, CHANGES_REQUESTED, APPROVED, BLOCKED.






