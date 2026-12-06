# EnviroWatch — Implemented Features & Architecture Report

This document summarizes every feature, endpoint, database table, AI workflow, security control, and mobile screen implemented in **EnviroWatch** (`TASK-001` through `TASK-015`), implementing the end-to-end civic action flow:

```text
REPORT → AI SCREENING → VERIFICATION → RISK MAPPING → NGO APPROVAL → COMMUNITY CLEANUP → VERIFIED COMPENSATION → RESOLUTION TRACKING
```

---

## 1. Authentication, Profiles & Account Management

- **Supabase Email/Password Auth (`mobile/lib/features/auth/`):**
  - Sign In and Create Account screens (`AuthScreen`) with live password strength evaluation (`Weak`, `Medium`, `Strong`) and Confirm Password matching.
  - Persistent session restoration, automatic single token-refresh retry on `401` (`ApiClient`), and Sign Out (`AuthController`).
  - `GoRouter` navigation guards (`app_router.dart`) routing unauthenticated users to `/auth`, users without profiles (`404 RESOURCE_NOT_FOUND` on `GET /api/v1/profile`) to `/profile-setup`, and offline/server failures to `/profile-retry` without wiping valid sessions.
- **Profile Dashboard (`mobile/lib/features/profile/`, `backend/app/api/v1/profile.py`):**
  - Unique `username` (`3–32` chars, `^[a-zA-Z0-9_.-]+$`) and `display_name` editing (`GET` / `PUT /api/v1/profile`) with inline `409 REPORT_CONFLICT` handling.
  - **Profile Avatar (`POST /api/v1/profile/avatar`, `DELETE /api/v1/profile/avatar`):** Isolated `ProfileAvatarService` supporting gallery/camera selection and `1:1` square preview in Flutter; backend sanitizes and square-crops to `512×512` (`sanitize_avatar_bytes`) and stores under `avatars/{user_id}/avatar.{ext}` (strictly separate from environmental report evidence).
  - **Dashboard Sections (`GET /api/v1/profile/dashboard`):**
    - 3-column Verified Contribution Stats (`Verified Reports`, `Completed Cleanups`, `Verified Hours`).
    - Earned Badges & Next Milestone Progress + full `BadgeCatalogueScreen`.
    - `My Reports`: user's own reports with signed thumbnail URLs, category, submission date, report status, AI screening outcome, verification status, and environmental resolution status (no exact GPS or internal hashes).
    - `My NGO Activities`: participation history clearly distinguishing `applied`, `accepted`, `confirmed`, `attended`, `completed`, `no_show`, and `cancelled`, plus hours, paid/unpaid status, compensation status, certificates, and training records.
    - `Certificates & Training`: verified NGO training completions and issued certificates.
  - **Auditable Account Deletion (`POST /api/v1/profile/delete`):**
    - Requires password reauthentication + explicit `"DELETE"` confirmation and displays clear retention/anonymization terms.
    - Removes avatar from Storage, deletes personal notifications/preferences, cancels upcoming cleanup applications, anonymizes `public.profiles` (`deleted_user_*`, `Deleted User`, `is_deleted = true`) while keeping `profiles.user_id` tombstones (`profiles_user_id_fkey` dropped in `0006`) so historical reports and funded cleanup audit records remain intact, deletes the Supabase Auth user via server-side `AuthAdminService`, and records an idempotent `public.account_deletion_audit` entry.

---

## 2. Camera-Only Environmental Reporting & Offline Drafts

- **Camera-Only Capture & Persistent Storage (`mobile/lib/features/report/`):**
  - `ReportMediaService` uses `ImageSource.camera` only (zero gallery picker in reporting UI).
  - Captured images are copied immediately into app-private persistent storage (`getApplicationDocumentsDirectory()/drafts/<idempotency_key>.<ext>`) before SQLite persistence.
  - Android `ImagePicker.retrieveLostData()` runs on startup (`main.dart`) to recover camera captures if Android kills `MainActivity`, routing `HomeShellScreen` directly to the `Report` tab.
- **Durable Offline `sqflite` Draft State Machine (`local_drafts_repository.dart`, `report_controller.dart`):**
  - Stable UUID `idempotency_key` generated once per capture; statuses include `needs_location`, `draft_local`, `analysis_failed`, `awaiting_user_review`, `not_reportable`, `pending_human_review`, and `submitted`.
  - Foreground-only location (`LocationService` via `geolocator`; never invents coordinates, saving as `needs_location` if denied/unavailable).
  - Offline drafts never auto-call Groq or auto-submit; resuming an `awaiting_user_review` draft opens `AiAnalysisReviewScreen` without re-calling `POST /api/v1/reports/analyze`.
  - Clean unsupported-feature card on Chrome/Web.

---

## 3. Image Sanitization, Layered Deduplication & AI Reportability Screening

- **Image Sanitization (`backend/app/ai/image_sanitizer.py`):**
  - Streamed 64 KiB chunk reading enforcing `MAX_IMAGE_SIZE_BYTES` (`5 MiB`), magic-byte + Pillow format validation (JPEG, PNG, WebP), decompression-bomb protection (`25M` pixels / `8192px`), EXIF orientation (`ImageOps.exif_transpose`), EXIF/GPS stripping, and **full RGB/RGBA color preservation** (never converting stored evidence to grayscale).
- **Pre-AI Layered Fingerprinting (`backend/app/ai/image_fingerprint.py`, `0004_image_fingerprints.sql`):**
  - Computes `original_sha256`, `canonical_pixel_sha256`, `phash` (using a separate temporary luminance copy), and `crop_resistant_hash`.
  - Global cross-user duplicate matching using exact coordinates (`location_exact`) and short-lived concurrency reservations (`public.image_fingerprint_reservations`) **before** any Groq or Storage call:
    - `409 DUPLICATE_REPORT` (same image, same area)
    - `409 IMAGE_REUSE_SUSPECTED` (same image, distant location)
    - `409 POSSIBLE_DUPLICATE` (moderate perceptual similarity without auto-rejecting distinct hazards)
- **Single-Call Groq Vision Screening (`backend/app/ai/workflow.py`, `schemas.py`):**
  - Deterministic LangGraph `StateGraph` calling `qwen/qwen3.8-27b` once (`max_retries=0`, `429 AI_QUOTA_EXHAUSTED` with `Retry-After`, per-user rate limit, zero `user_description` in prompt, in-image text treated as untrusted data).
  - Backward-compatible V1 & V2 `AIAnalysisResult` parsing (`schema_version = "2"` for new analyses).
  - Separates `reportability` (`reportable`, `not_reportable`, `uncertain`), `hazard_certainty` (`standard_observable`, `visually_suspected_hazardous`, `ambiguous_requires_human_review` — never `confirmed_toxic`), `ai_confidence`, `environmental_severity`, and informational `waste_regulatory_hint`.
  - Deterministic guardrails prevent `visually_suspected_hazardous` or non-empty `hazardous_indicators` from being marked `not_reportable` (forcing `uncertain` + `requires_human_review = True`), and reject diagnostic/toxicity claims (`confirmed toxic`, `confirmed chemical`, `confirmed disease`, `outbreak`, etc.).
  - Submission gating (`POST /api/v1/reports`): `not_reportable` cannot enter clusters/risk/funding (with optional `request_human_review` dispute -> `pending_human_review`); `uncertain` routes to `pending_human_review`; `reportable` transitions to `submitted` and triggers clustering.

---

## 4. Geo-Privacy, Deterministic Clustering, Risk Engine & India-Wide Map

- **Geo-Privacy & Clustering (`backend/app/services/geo_privacy.py`, `clustering_service.py`):**
  - India-wide support (`200m` metric grid generalization for `location_public` and `center_public` across India's latitudes; `location_exact` never exposed publicly).
  - Non-chaining spatial-temporal clustering (`100m`, `48h`, `>= 3` reports, `>= 2` distinct users; `other_uncertain` never bridges unrelated hazards).
  - Centralized eligibility predicates (`CLUSTER_ELIGIBLE_REPORT_STATUSES`, `MAP_VISIBLE_CLUSTER_STATUSES`) excluding `not_reportable`, `rejected`, and unverified `pending_human_review` reports.
- **Deterministic Risk & In-App Alerts (`risk_service.py`, `alert_service.py`):**
  - Transparent rule-based priority (`low`, `moderate`, `high`, `insufficient_evidence`; insufficient evidence never defaults to `low`).
  - Opt-in proximity alerts with `24h` suppression window (`GET /alerts`, `PATCH /alerts/{id}/read`, `GET`/`PATCH /alerts/preferences`).
- **Interactive Map (`mobile/lib/features/map/`):**
  - `flutter_map` + OpenStreetMap tiles (configurable `MAP_TILE_URL`, `userAgentPackageName: 'com.envirowatch.envirowatch'`, visible `© OpenStreetMap contributors` attribution).
  - Starts on user GPS (`zoom: 14`) or India geographic center (`20.5937, 78.9629`, `zoom: 5.0`), debounces movement (`350ms`) with stale-response discard, enforces `10°` bbox span guard (`requiresZoomIn`), distinguishes consolidated hotspot risk zones from individual report pins, labels `insufficient_evidence` as `Insufficient Data`, and displays `remediationStatus`, `requiresReassessment`, and `View Cleanup Opportunity` in `HotspotDetailSheet`.

---

## 5. NGO Verification, Cleanup Opportunities & Anti-Abuse Controls

- **Backend Endpoints (`backend/app/api/v1/cleanups.py`, `reports.py`, `report_repository.py`):**
  - `POST /api/v1/reports/{id}/verify`: NGO/reviewer human inspection transitioning reports to `verified` (entering clustering) or `rejected`.
  - `GET /api/v1/cleanups`, `GET /api/v1/cleanups/{id}`: Public-safe cleanup listings with generalized locations, safety/role/shift terms, funding status, and `user_is_original_reporter`.
  - `POST /api/v1/cleanups`: Approved NGO members propose cleanup projects for verified/active clusters (blocking duplicate active projects on the same cluster and flagging nearby overlaps for review).
  - `POST /api/v1/cleanups/{id}/approve-funding`: Independent `reviewer`/`admin` authorization (API + DB trigger `enforce_cleanup_funding_authorization` block creator self-approval and same-NGO member collusion).
  - `POST /api/v1/cleanups/{id}/apply` & `PATCH /api/v1/cleanups/{id}/applications/{app_id}`: Enforces original-reporter paid exclusion across **all** `cluster_reports` for that incident (API + DB trigger `enforce_original_reporter_cleanup_rule`), while allowing `volunteer_unpaid` (training, verified hours, certificates) and paid participation on unrelated incidents.
  - `POST /api/v1/cleanups/{id}/attendance` & `POST /api/v1/cleanups/{id}/complete`: Records supervisor-verified hours, training completion, certificates, off-app `compensation_status` (`not_applicable`, `pending_payout`, `paid_verified`), waste handover, and transitions the cluster to `reassessment_needed` / `completed_pending_reassessment` without automatically downgrading risk.
- **Flutter Cleanups & NGO Flows (`mobile/lib/features/cleanups/`):**
  - `CleanupsTabScreen`, `CleanupDetailSheet` (disabling Paid for original reporters with clear volunteer explanation), and `NgoActionsSheet` (`Verify Report`, `Propose Cleanup`, `Approve Funding`, `Record Attendance`, `Complete Cleanup`).

---

## 6. Non-Monetary Badges & Participation Reliability (No-Show Restrictions)

- **Recognition-Only Badging (`backend/app/services/badge_service.py`, `0006_profile_badges_restrictions_deletion.sql`):**
  - **Reporting (`1, 5, 10, 25, 50, 100`):** `First Observer`, `Community Watcher`, `Environmental Sentinel`, `Neighbourhood Guardian`, `Eco Advocate`, `Eco Champion` — counting only unique verified reportable incidents (deduplicated by `cluster_id`; excluding duplicates, `not_reportable`, rejected, and unreviewed reports).
  - **Cleanup (`1, 5, 10, 25`):** `First Responder`, `Community Helper`, `Cleanup Champion`, `Eco Leader` — counting only NGO-verified attendance + completed cleanups (paid or unpaid volunteer).
  - **Training:** `Environmental Safety Trained`, `Waste Segregation Learner`, `Community Cleanup Contributor` — awarded only on NGO-verified training completion.
  - Backend-only recalculation with automatic revocation if evidence is later invalidated.
- **No-Show Allegations, Appeals & Progressive Restrictions (`backend/app/services/restriction_service.py`, `moderation.py`):**
  - Penalty-free cancellation before `cancellation_deadline` (`POST /api/v1/cleanups/{id}/cancel`).
  - NGO supervisors submit no-show allegations (`POST /api/v1/cleanups/{id}/no-show`, unique per application) which notify the user and **never** auto-restrict.
  - Independent `reviewer`/`admin` (non-member of the NGO) confirms or rejects (`POST /api/v1/moderation/no-shows/{id}/decide`).
  - Progressive rolling 12-month temporary restrictions: 1st confirmed (`30d`), 2nd (`60d`), 3rd+ (`90d` + manual review; no permanent automatic ban).
  - Appeals (`POST /api/v1/restrictions/{id}/appeal`, `POST /api/v1/moderation/appeals/{id}/decide`) overturn restrictions when approved; expired restrictions restore access automatically.
  - **Enforcement:** Active restrictions return `403 ACCOUNT_RESTRICTED` (`restriction_reason`, `restricted_until`, `blocked_action`, `appeal_status`) **before Groq inference** on `POST /reports/analyze`, `POST /reports`, and `POST /cleanups/{id}/apply`, while preserving read-only access to map, cleanups, alerts, profile history, and appeals.

---

## 7. Design System & UI Consistency

- **Typography:** Offline-bundled `Source Sans 3` (`400`, `500`, `600`, `700`) across the entire Flutter app.
- **Themes:** WCAG 2.2 AA Light (`#FFF9EF` Soft Cream, `#FFFFFF` cards, `#546B41` Deep Olive) and Dark (`#121511`, `#1C211A`, `#5E7848`) themes with `16dp` cards, `48dp`/`12dp` inputs & buttons, `1dp` `#74796E` / `#8E9889` interactive input borders, and custom vector `EnviroWatchLogo`.
- **Navigation:** 5-tab `NavigationBar` (`Map`, `Report`, `Cleanups`, `Alerts`, `Profile`) with zero cash-for-reporting `Rewards` tabs.
