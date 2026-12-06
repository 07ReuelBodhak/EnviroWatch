# EnviroWatch

**EnviroWatch** is an AI-powered, India-wide community environmental monitoring, risk-awareness, and verified cleanup platform designed for citizens, independent reviewers, and environmental NGOs.

```text
REPORT → AI SCREENING → VERIFICATION → RISK MAPPING → NGO APPROVAL → COMMUNITY CLEANUP → VERIFIED COMPENSATION → RESOLUTION TRACKING
```

---

## 1. Project Introduction & Problem Statement

Urban and semi-urban communities across India face recurring environmental hazards—blocked stormwater drains, overflowing mixed waste, construction debris dumping, and waste near water bodies—while civic reporting platforms often suffer from three structural failures:

1. **Noise & Spam:** Minor, isolated litter (such as a single wrapper on a roadside) floods reporting feeds and obscures genuine environmental hazards.
2. **Perverse Incentives:** Paying or rewarding users per photograph encourages staged dumping, duplicate uploads, and low-quality submissions.
3. **Disconnected Action:** Reports rarely connect to verified local NGO cleanups, transparent participant compensation, or post-cleanup reassessment to confirm whether the problem was actually resolved.

---

## 2. Purpose & How EnviroWatch Solves It

EnviroWatch connects citizen reporting, AI-assisted reportability screening, deterministic geographical risk monitoring, NGO-led cleanup coordination, and verified environmental improvement without **ever** rewarding pollution:

- **Zero Cash-for-Reporting:** Citizens never earn money, tokens, or points for uploading photos.
- **AI Reportability Screening (`D-014`):** A single-call Groq Vision workflow filters out insignificant litter (`not_reportable`) while routing genuine hazards (`reportable`) and visually suspected hazardous materials (`uncertain` / human review) into verified civic workflows.
- **Anti-Abuse Cleanup Participation:** Original reporters may volunteer unpaid on incidents they reported (earning verified hours, training, and certificates), but are blocked at both the API and PostgreSQL trigger layers from receiving paid compensation for their own reported incidents.
- **Independent Funding & Moderation:** NGO coordinators cannot approve funding for their own organization's cleanup projects, and NGO no-show allegations require independent reviewer confirmation before any temporary restriction takes effect.

---

## 3. Complete End-to-End Workflow

1. **Camera-Only Capture & Offline Drafts:** A citizen captures an environmental photo using the device camera (no gallery picker for reports). The image is saved to app-private storage with a durable `sqflite` draft and foreground GPS coordinates.
2. **Pre-AI Sanitization & Deduplication:** The backend validates file size (`<= 5 MiB`), magic bytes, and pixel bounds, strips EXIF/GPS metadata while preserving RGB/RGBA color, and checks global SHA-256, canonical pixel hash, perceptual hash (`pHash`), and crop-resistant hash reservations before calling Groq or Storage.
3. **AI Vision Screening (`qwen/qwen3.8-27b`):** A LangGraph `StateGraph` classifies the image into `reportable`, `not_reportable`, or `uncertain` with separate `ai_confidence`, `environmental_severity`, `hazard_certainty`, and non-diagnostic observations.
4. **User Review & Submission Gating:** `reportable` drafts proceed to `submitted`; `uncertain` drafts route to `pending_human_review`; `not_reportable` drafts are blocked from hotspots and funding (with an optional human-review dispute).
5. **Geo-Privacy & Deterministic Clustering:** Exact coordinates remain private (`location_exact`); public endpoints snap locations to a `200m` metric grid (`location_public`). Eligible reports within `100m` and `48h` (with `>= 3` reports and `>= 2` distinct users) form non-chaining clusters scored into `low`, `moderate`, `high`, or `insufficient_evidence`.
6. **NGO Verification & Cleanup Coordination:** Approved NGO members verify reports, propose cleanup projects, and request funding approval from an independent platform `reviewer`/`admin`.
7. **Community Participation & Verification:** Citizens apply as volunteers or paid workers (subject to original-reporter and no-show restriction checks). Supervisors record attendance, verified hours, training completion, certificates, and off-app compensation status.
8. **Resolution Reassessment:** Completed cleanups transition clusters to `reassessment_needed` / `completed_pending_reassessment` rather than automatically marking an area safe without field verification.

---

## 4. Main Features Already Implemented

- **Supabase Email/Password Auth & Session Handling:** Sign In / Create Account with password strength meter, `401` single token-refresh retry, and `GoRouter` guards.
- **Profile Dashboard (`D-015`):** Unique `username` and `display_name` editing, isolated `512×512` square-cropped avatar upload/removal, 3-column verified contribution stats, earned badges & badge catalogue, `My Reports`, `My NGO Activities`, `Certificates & Training`, restriction banner/appeals, and auditable account deletion.
- **Camera-Only Reporting & Offline Drafts:** `ImageSource.camera` enforcement, Android `retrieveLostData()` recovery, `sqflite` offline queue, and Stitch-aligned AI review screen.
- **India-Wide Interactive Risk Map:** `flutter_map` + OpenStreetMap tiles, `10°` bounding-box guard, `350ms` viewport debounce, user location & accuracy marker, category/priority filters, risk legend, hotspot detail sheet, and privacy-safe report detail sheet.
- **NGO Cleanups & Moderation APIs:** Cleanup discovery, applications, attendance, completion, funding approval, and progressive no-show restriction/appeal endpoints.

---

## 5. AI Architecture & Groq Vision Integration

Implemented in [`backend/app/ai/workflow.py`](backend/app/ai/workflow.py) and [`backend/app/ai/schemas.py`](backend/app/ai/schemas.py):

- **Model & Orchestration:** Single-call LangGraph `StateGraph` invoking Groq Vision (`GROQ_VISION_MODEL=qwen/qwen3.8-27b`, `max_retries=0`, `GROQ_TIMEOUT_SECONDS=15.0`).
- **Prompt Isolation & Untrusted Image Guard:** User-supplied text (`user_description`) is never injected into the vision prompt; any text visible inside photographs is treated as untrusted data.
- **Quota & Rate Limits:** Per-user hourly rate limit (`ANALYZE_USER_RATE_LIMIT_PER_HOUR=20`) and `429 AI_QUOTA_EXHAUSTED` propagation with `Retry-After` headers.
- **V1/V2 Schema Compatibility:** New analyses emit `schema_version = "2"` while preserving V1 parsing compatibility.
- **Non-Diagnostic Guardrails:** Deterministic post-processing rejects diagnostic/toxicity claims (`confirmed_toxic`, `confirmed disease`, `outbreak`) and forces any `visually_suspected_hazardous` or non-empty `hazardous_indicators` item away from `not_reportable` into `uncertain` (`requires_human_review = True`).

---

## 6. Image Sanitization & Duplicate Detection

Implemented in [`backend/app/ai/image_sanitizer.py`](backend/app/ai/image_sanitizer.py) and [`backend/app/ai/image_fingerprint.py`](backend/app/ai/image_fingerprint.py):

- **Sanitization:** Stream-reads uploads in 64 KiB chunks (`MAX_IMAGE_SIZE_BYTES = 5 MiB`), verifies JPEG/PNG/WebP magic bytes and Pillow decoding, enforces decompression-bomb limits (`25M` pixels / `8192px` max dimension), applies `ImageOps.exif_transpose`, strips EXIF/GPS metadata, and preserves full RGB/RGBA color.
- **Layered Fingerprinting:** Computes `original_sha256`, `canonical_pixel_sha256`, `phash` (via temporary luminance copy), and `crop_resistant_hash`.
- **Pre-AI Concurrency & Global Matching:** Acquires short-lived reservations (`public.image_fingerprint_reservations`) and checks `public.image_fingerprints` across all users within `DUPLICATE_WINDOW_DAYS = 30` before Groq or Storage calls, returning `409 DUPLICATE_REPORT`, `409 IMAGE_REUSE_SUSPECTED`, or `409 POSSIBLE_DUPLICATE`.

---

## 7. Camera-Only Reporting & Offline Drafts

Implemented in [`mobile/lib/features/report/`](mobile/lib/features/report/):

- `ReportMediaService` uses `ImageSource.camera` exclusively—no gallery picker exists in the reporting flow.
- Captured photos are copied immediately into app-private persistent storage (`getApplicationDocumentsDirectory()/drafts/<idempotency_key>.<ext>`).
- `main.dart` invokes `ImagePicker.retrieveLostData()` on Android startup to recover interrupted camera captures.
- `local_drafts_repository.dart` persists drafts in `sqflite` with states `needs_location`, `draft_local`, `analysis_failed`, `awaiting_user_review`, `not_reportable`, `pending_human_review`, and `submitted`.
- Resuming an `awaiting_user_review` draft reopens `AiAnalysisReviewScreen` without re-calling `POST /api/v1/reports/analyze`.

---

## 8. AI Reportability Outcomes & Human Verification

- **`reportable`:** Finalizes via `POST /api/v1/reports` into `submitted` and triggers clustering/risk scoring.
- **`not_reportable`:** Cannot enter hotspots, risk scoring, or funded cleanups; citizens may optionally submit `request_human_review = true` to dispute into `pending_human_review`.
- **`uncertain`:** Automatically routes to `pending_human_review` for NGO/reviewer inspection.
- **Human Verification (`POST /api/v1/reports/{id}/verify`):** Approved NGO members or platform reviewers transition reports to `verified` (cluster-eligible) or `rejected`.

---

## 9. Geographical Clustering & Environmental Risk Assessment

Implemented in [`backend/app/services/clustering_service.py`](backend/app/services/clustering_service.py) and [`backend/app/services/risk_service.py`](backend/app/services/risk_service.py):

- **Non-Chaining Clustering:** Groups eligible reports (`submitted`, `verified`) within `CLUSTER_RADIUS_METRES = 100` and `CLUSTER_WINDOW_HOURS = 48` requiring `HOTSPOT_MIN_REPORTS = 3` and `HOTSPOT_MIN_DISTINCT_USERS = 2`. `other_uncertain` reports never bridge unrelated categories.
- **Deterministic Risk Scoring:** Computes `low`, `moderate`, `high`, or `insufficient_evidence` with human-readable `rationale` and `limitations` arrays. Insufficient evidence never defaults to `low`.

---

## 10. India-Wide Interactive Map

Implemented in [`mobile/lib/features/map/`](mobile/lib/features/map/) and [`backend/app/api/v1/map_features.py`](backend/app/api/v1/map_features.py):

- Uses `flutter_map` with OpenStreetMap tiles (`MAP_TILE_URL`, `userAgentPackageName: 'com.envirowatch.envirowatch'`, visible `© OpenStreetMap contributors` attribution).
- Starts on user GPS when permitted (`zoom: 14.0`, with distinct current-location & accuracy marker) or India geographic center (`20.5937, 78.9629`, `zoom: 5.0`) without hardcoding any personal city.
- Enforces `MAX_MAP_SPAN_DEGREES = 10.0` with quick zoom-in controls (`+` / `-` and recenter button), `350ms` debounce, category/priority filter chips, and a compact risk legend (`Low`, `Moderate`, `High`, `Insufficient Data`).
- Separates backend `/api/v1/map/features` errors from OSM tile-loading errors so partial failures remain usable.
- Tapping a cluster opens `HotspotDetailSheet`; tapping an individual report opens a privacy-safe report detail sheet (`GET /api/v1/reports/{id}`) displaying category, AI observation, public author label (`display_name` / `username` or `"Community member"`), timestamp, verification/severity/reportability badges, authorized thumbnail, and hotspot link.

---

## 11. User Profiles, Achievements & Badges

Implemented in [`backend/app/services/badge_service.py`](backend/app/services/badge_service.py), [`backend/app/api/v1/profile.py`](backend/app/api/v1/profile.py), and [`mobile/lib/features/profile/`](mobile/lib/features/profile/):

- **Recognition-Only Badges (13 seeded in `0006`):**
  - **Reporting (`1, 5, 10, 25, 50, 100`):** `First Observer` through `Eco Champion` (deduplicated by `cluster_id`; excludes `not_reportable`, duplicates, and rejected reports).
  - **Cleanups (`1, 5, 10, 25`):** `First Responder` through `Eco Leader` (NGO-verified attendance + completed cleanups).
  - **Training:** `Environmental Safety Trained`, `Waste Segregation Learner`, `Community Cleanup Contributor`.
- Backend recalculates badges deterministically and revokes badges if underlying evidence is invalidated.

---

## 12. NGO Verification & Cleanup Opportunities

Implemented in [`backend/app/api/v1/cleanups.py`](backend/app/api/v1/cleanups.py) and [`mobile/lib/features/cleanups/`](mobile/lib/features/cleanups/):

- Approved NGO members can propose cleanup projects (`POST /api/v1/cleanups`) for verified/active clusters; duplicate active projects on the same cluster are blocked.
- Independent platform `reviewer`/`admin` users approve funding (`POST /api/v1/cleanups/{id}/approve-funding`).
- Citizens browse opportunities in `CleanupsTabScreen`, view safety/shift/stipend terms in `CleanupDetailSheet`, and apply as `volunteer_unpaid` or `paid_participant`.

---

## 13. Participation, Compensation & No-Show Rules

- **Original-Reporter Exclusion:** Checked across all `cluster_reports` for an incident (API + PostgreSQL trigger `enforce_original_reporter_cleanup_rule`). Original reporters can participate unpaid (earning hours, training, certificates) and remain eligible for paid work on unrelated incidents.
- **No-Show Allegations & Progressive Restrictions (`backend/app/services/restriction_service.py`):**
  - Penalty-free cancellation before `cancellation_deadline` (`POST /api/v1/cleanups/{id}/cancel`).
  - NGO supervisors submit no-show allegations (`POST /api/v1/cleanups/{id}/no-show`), which notify the user without auto-restricting.
  - Independent reviewers confirm/reject (`POST /api/v1/moderation/no-shows/{id}/decide`), applying rolling 12-month temporary restrictions (`30d` → `60d` → `90d + manual review`), appealable via `POST /api/v1/restrictions/{id}/appeal`.
  - Active restrictions return `403 ACCOUNT_RESTRICTED` before Groq inference and write actions while keeping read-only views accessible.

---

## 14. Security, GPS Privacy & Evidence-Integrity Controls

- **JWT Verification:** `ES256`/`RS256` JWKS verification with `leeway=30` (or configured `HS256`); `user_id` derived strictly from verified `sub` claims.
- **GPS Privacy:** `location_exact` is never returned on public map, hotspot, cleanup, or non-owner report responses; `location_public` uses a `200m` grid snap.
- **Storage Isolation:** Evidence photos reside in private Supabase Storage (`report-media`) under `reports/{user_id}/{report_id}.{ext}`; avatars reside under `avatars/{user_id}/avatar.{ext}`. Access uses short-lived signed URLs (`SIGNED_URL_TTL_SECONDS = 120`).
- **Database Integrity:** Row-Level Security (RLS) enabled across user tables; default-deny RLS on `image_fingerprints` and `image_fingerprint_reservations`; anti-abuse triggers on funding approval and original-reporter payouts.

---

## 15. Technology Stack

| Layer | Technologies |
|---|---|
| **Backend API** | Python 3.12+ / 3.14, FastAPI `0.165.2`, Uvicorn `0.55.0`, Pydantic Settings `2.16.4`, `asyncpg` `0.32.0`, `PyJWT[crypto]` `2.15.1` |
| **AI & Media** | LangGraph `1.2.25`, Groq SDK `1.7.0` (`qwen/qwen3.8-27b`), Pillow `13.0.0`, `imagehash` `4.3.2`, NumPy, SciPy, PyWavelets |
| **Database & Auth** | Supabase (Auth JWKS, PostgreSQL + PostGIS, Private Storage) |
| **Mobile & Web** | Flutter (`flutter_map`, `latlong2`, `geolocator`, `image_picker`, `sqflite`, `supabase_flutter`, `go_router`, `http`) |
| **Testing** | `pytest` (`9.2.0`), `flutter_test` |

---

## 16. Architecture Diagram

```mermaid
flowchart LR
    Mobile["Flutter App (Android / Web)"] -->|Bearer JWT| API["FastAPI Backend (/api/v1)"]
    Mobile -->|Auth| SupaAuth["Supabase Auth (JWKS)"]
    Mobile -->|Tiles| OSM["OpenStreetMap Tiles"]
    API -->|Sanitize + Hash| Dedup["Image Sanitizer & Fingerprint Guard"]
    Dedup -->|Single Vision Call| Groq["LangGraph + Groq (qwen/qwen3.8-27b)"]
    API -->|asyncpg Pool| PG["Supabase PostgreSQL + PostGIS"]
    API -->|Signed URLs / Private Media| Storage["Supabase Private Storage"]
```

---

## 17. Database Tables & Migration Overview

Located in [`supabase/migrations/`](supabase/migrations/):

| Migration | Scope | Live DB Status |
|---|---|---|
| `0001_database_foundation.sql` | `profiles`, `reports`, `report_media`, `ai_analyses`, `report_status_events`, PostGIS `GiST` indexes | Applied |
| `0002_rls_and_storage.sql` | RLS policies + private `report-media` Storage bucket policies | Applied |
| `0003_clustering_risk_alerts.sql` | `incident_clusters`, `cluster_reports`, `risk_assessments`, `notification_preferences`, `notifications` | Applied |
| `0004_image_fingerprints.sql` | `image_fingerprints`, `image_fingerprint_reservations` (default-deny RLS) | Applied |
| `0005_reportability_and_ngo_cleanups.sql` | Reportability/remediation columns, `user_roles`, `ngo_partners`, `ngo_members`, `report_verifications`, `cleanup_projects`, `cleanup_applications`, `cleanup_attendance_records`, `cleanup_completion_records`, anti-abuse triggers | Applied |
| `0006_profile_badges_restrictions_deletion.sql` | `badge_definitions` (13 seeded), `user_badges`, `no_show_allegations`, `account_restrictions`, `restriction_appeals`, `account_deletion_audit`, profile tombstone retention | Written, **not yet applied live** |

---

## 18. Important API Endpoint Inventory

All endpoints are prefixed with `/api/v1` (except health metadata):

- **Health:** `GET /api/v1/health`
- **Profile & Account:** `GET /api/v1/profile`, `PUT /api/v1/profile`, `GET /api/v1/profile/dashboard`, `POST /api/v1/profile/avatar`, `DELETE /api/v1/profile/avatar`, `POST /api/v1/profile/delete`
- **Reports:** `POST /api/v1/reports/analyze`, `POST /api/v1/reports`, `GET /api/v1/reports/nearby`, `GET /api/v1/reports/{report_id}`, `PATCH /api/v1/reports/{report_id}`, `POST /api/v1/reports/{report_id}/verify`
- **Map & Hotspots:** `GET /api/v1/map/features`, `GET /api/v1/hotspots/{hotspot_id}`
- **Alerts:** `GET /api/v1/alerts`, `PATCH /api/v1/alerts/{alert_id}/read`, `GET /api/v1/alerts/preferences`, `PATCH /api/v1/alerts/preferences`
- **Cleanups & NGO:** `GET /api/v1/cleanups`, `GET /api/v1/cleanups/{project_id}`, `POST /api/v1/cleanups`, `POST /api/v1/cleanups/{project_id}/approve-funding`, `POST /api/v1/cleanups/{project_id}/apply`, `PATCH /api/v1/cleanups/{project_id}/applications/{application_id}`, `POST /api/v1/cleanups/{project_id}/cancel`, `POST /api/v1/cleanups/{project_id}/attendance`, `POST /api/v1/cleanups/{project_id}/complete`, `POST /api/v1/cleanups/{project_id}/no-show`
- **Restrictions & Moderation:** `POST /api/v1/restrictions/{restriction_id}/appeal`, `POST /api/v1/moderation/no-shows/{allegation_id}/decide`, `POST /api/v1/moderation/appeals/{appeal_id}/decide`

---

## 19. Local Development Setup

1. **Backend virtual environment:**
   ```powershell
   backend\.venv\Scripts\uvicorn.exe app.main:app --app-dir backend --host 127.0.0.1 --port 8000 --reload
   ```
2. **Verify health:** `http://127.0.0.1:8000/api/v1/health`
3. **Run Flutter (Physical Android via USB or Chrome):**
   ```powershell
   adb reverse tcp:8000 tcp:8000
   cd mobile
   flutter run -d <DEVICE_ID> `
     --dart-define=SUPABASE_URL=https://your-project.supabase.co `
     --dart-define=SUPABASE_PUBLISHABLE_KEY=your_publishable_key `
     --dart-define=API_BASE_URL=http://127.0.0.1:8000
   ```
   To launch with the **isolated local Demo Mode** (no production DB writes):
   ```powershell
   flutter run -d <DEVICE_ID> --dart-define=DEMO_MODE=true --dart-define=SUPABASE_URL=https://demo.invalid --dart-define=SUPABASE_PUBLISHABLE_KEY=demo
   ```

---

## 20. Required Environment Variables

Never commit `.env` or secret values.

| Variable | Required | Description |
|---|---|---|
| `SUPABASE_URL` | Yes | Supabase project URL (`https://<ref>.supabase.co`), used for JWKS JWT verification and Storage REST calls |
| `SUPABASE_PUBLISHABLE_KEY` | Yes | Public anon/publishable key used by Flutter client and Supabase auth |
| `SUPABASE_SECRET_KEY` | Yes | Server-side secret key for private Storage uploads/signed URLs and Auth Admin user deletion |
| `DATABASE_URL` | Yes | PostgreSQL / Supavisor transaction pooler DSN (`ssl=require`) |
| `GROQ_API_KEY` | Yes | Groq API key for vision screening |
| `GROQ_VISION_MODEL` | Yes | Vision model ID (configured as `qwen/qwen3.8-27b`) |
| `GROQ_MODEL` | Optional | General Groq model setting (`openai/gpt-oss-120b`) |
| `SUPABASE_STORAGE_BUCKET` | Optional | Private Storage bucket name (default: `report-media`) |
| `SUPABASE_JWT_ALGORITHM` | Optional | `ES256` (default), `RS256`, or `HS256` |
| `SUPABASE_JWT_SECRET` | If `HS256` | HMAC secret if `HS256` is used instead of JWKS |
| `ALLOWED_CORS_ORIGINS` | Production | Comma-separated allowed origins (defaults to localhost regex if unset) |
| `PYTHON_VERSION` | Render | Pinned Render Python runtime (`3.12.11` in `render.yaml`) |

---

## 21. Backend Deployment Instructions for Render

The repository includes [`render.yaml`](render.yaml) and [`.python-version`](.python-version) configured for Render's native Python runtime:

- **Root Directory:** `backend`
- **Build Command:** `pip install -r requirements.txt`
- **Start Command:** `uvicorn app.main:app --host 0.0.0.0 --port $PORT`
- **Health Check Path:** `/api/v1/health`
- **Database & Storage:** Continues using Supabase PostgreSQL/PostGIS (`DATABASE_URL`) and private Supabase Storage (`SUPABASE_STORAGE_BUCKET`), avoiding ephemeral Render disk storage.

**Post-deployment steps:**
1. Create a Web Service on Render connected to this repository (or use **Blueprints** with `render.yaml`).
2. Add all required secret environment variables in the Render dashboard (`SUPABASE_URL`, `SUPABASE_PUBLISHABLE_KEY`, `SUPABASE_SECRET_KEY`, `DATABASE_URL`, `GROQ_API_KEY`, `GROQ_VISION_MODEL`).
3. Verify `GET https://<your-render-service>.onrender.com/api/v1/health` returns `{"status":"ok","db":"ok"}`.
4. Pass `--dart-define=API_BASE_URL=https://<your-render-service>.onrender.com` when building/running the Flutter client.

---

## 22. Android Application Setup

- Configure `--dart-define=SUPABASE_URL=...`, `--dart-define=SUPABASE_PUBLISHABLE_KEY=...`, and `--dart-define=API_BASE_URL=...` at build/run time (`mobile/lib/core/config/app_config.dart`).
- Android permissions in `AndroidManifest.xml` include `INTERNET`, `CAMERA`, `ACCESS_FINE_LOCATION`, and `ACCESS_COARSE_LOCATION`.
- For physical USB debugging against a local backend, run `adb reverse tcp:8000 tcp:8000` and set `API_BASE_URL=http://127.0.0.1:8000` (the default `10.0.2.2:8000` targets the Android Emulator host loopback).

---

## 23. Application Screens & Design Renders

Approved Stitch UI renders and candidates stored in the repository (live device screenshots can be captured using the isolated Demo Mode):

| Screen | Asset |
|---|---|
| AI Analysis Results & Submit (Approved Source) | [`ai-analysis-results-submit.png`](.stitch/source/ai-analysis-results-submit.png) |
| Login / Register (Candidate) | [`login-source-sans-3.png`](.stitch/candidates/login-source-sans-3.png) |
| Profile Dashboard (Candidate) | [`profile-dashboard-candidate.png`](.stitch/candidates/profile-dashboard-candidate.png) |
| Cleanups (Candidate) | [`cleanups-candidate.png`](.stitch/candidates/cleanups-candidate.png) |
| Dark Mode (Candidate) | [`dark-mode-candidate.png`](.stitch/candidates/dark-mode-candidate.png) |

---

## 24. Implementation Status Breakdown

### Implemented and verified
- FastAPI modular-monolith backend, `/api/v1/health`, JWKS JWT verification, centralized `Settings`, and `asyncpg` pool (`TASK-002`, `TASK-003`).
- Image sanitization, SHA-256 / pHash / crop-resistant deduplication, and single-call `qwen/qwen3.8-27b` LangGraph vision screening (`TASK-005`, `TASK-009`).
- Geo-privacy (`200m` grid), non-chaining clustering, deterministic risk scoring, and opt-in proximity alerts (`TASK-004`, `TASK-008`).
- Migrations `0001` through `0005` applied to Supabase.
- Automated backend tests (`pytest` suite with mocked DB/Storage/Groq doubles) and earlier Flutter tests (`TASK-001`–`TASK-015`).

### Implemented but not live-verified
- Migration `0006_profile_badges_restrictions_deletion.sql` (written and tested against unit/API doubles, **not yet applied** to the live Supabase database).
- Render deployment configuration (`render.yaml`, `.python-version`, `ALLOWED_CORS_ORIGINS` support) — ready for Render, not yet deployed live.
- Map UI fixes (initial zoom, user location & accuracy marker, separated tile vs API error banners, risk legend, enhanced report detail sheet) and isolated Demo Mode — Flutter CLI checks were intentionally skipped per submission instructions.

### Partially implemented
- **NGO & Reviewer Moderation UI:** Backend endpoints exist for report verification, cleanup creation, funding approval, attendance, completion, no-show allegations, and appeal decisions, and basic `NgoActionsSheet` actions exist in Flutter, but there is **no dedicated NGO login/portal or full reviewer moderation queue UI**.
- **Field Reassessment Workflow:** Clusters track `reassessment_needed` / `completed_pending_reassessment` and display reassessment notices, but an end-to-end post-cleanup re-survey UI flow is minimal.

### Not implemented — planned for future
- Dedicated NGO registration, onboarding, document verification, and separate NGO web/mobile dashboard.
- Live payment gateway / UPI / escrow payout integration (compensation is currently tracked as off-app status metadata: `not_applicable`, `pending_payout`, `paid_verified`).
- Live production cleanup funding disbursement infrastructure.
- Google OAuth sign-in (deferred in favor of email/password).
- Google Play Integrity / Device Attestation enforcement.

### Known limitations
- **No separate staging Supabase project:** A single Supabase project is configured locally; demo data is therefore isolated in client-side `DEMO_MODE` rather than seeded into production tables.
- **Physical device connectivity:** Running the mobile app against `127.0.0.1` without `adb reverse` or a deployed Render `API_BASE_URL` causes `Network request failed. Please try again.` on API calls.
- **On-device AI / offline vision:** Vision analysis requires network connectivity to the backend and Groq API; offline mode queues camera drafts locally until online.

---

## 25. Future Development Roadmap

1. Apply `0006_profile_badges_restrictions_deletion.sql` to Supabase and deploy the FastAPI backend to Render.
2. Build a dedicated NGO & Platform Reviewer moderation portal for verification, funding approvals, and no-show/appeal review.
3. Integrate verified off-platform/UPI payout webhooks and audited NGO grant accounting.
4. Add Play Integrity hardware attestation and Google OAuth.
5. Implement structured post-cleanup field reassessment workflows.
