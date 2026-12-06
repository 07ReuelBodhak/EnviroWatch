# API Contracts

Status: **PROPOSED FOR APPROVAL (`ARCH-001`)** — Aligned with `docs/srs.pdf` (Section 9, pp. 14–15), `ARCHITECTURE.md`, `DATA_MODEL.md`, and `AI_WORKFLOW.md`.

> **Ownership & Security:** FastAPI owns all business API contracts under `/api/v1`. Every endpoint (except `GET /health`) requires `Authorization: Bearer <supabase_jwt>`. FastAPI derives `user_id` strictly from verified JWT claims and never trusts a client-supplied `user_id` (`FR-AUTH-008`, `FR-AUTH-009`). Public responses never include `location_exact`, `email`, or private storage keys (`NFR-PRIV-001`, `NFR-PRIV-002`).

## 1. Error Envelope & Stable Error Codes (`docs/srs.pdf` p. 15)

All non-2xx responses return:
```json
{
  "error": {
    "code": "VALIDATION_ERROR",
    "message": "Human-readable message without secrets or stack traces",
    "details": {}
  }
}
```
Allowed codes: `AUTH_REQUIRED` (401), `FORBIDDEN` (403), `ACCOUNT_RESTRICTED` (403), `RESOURCE_NOT_FOUND` (404), `REPORT_CONFLICT` (409), `DUPLICATE_REPORT` (409), `IMAGE_REUSE_SUSPECTED` (409), `POSSIBLE_DUPLICATE` (409), `IMAGE_TOO_LARGE` (413), `IMAGE_TYPE_UNSUPPORTED` (415), `VALIDATION_ERROR` (422), `LOCATION_UNAVAILABLE` (422), `RATE_LIMITED` (429), `AI_QUOTA_EXHAUSTED` (429), `AI_PROVIDER_UNAVAILABLE` (503), `AI_OUTPUT_INVALID` (502), `INTERNAL_ERROR` (500).

## 2. Endpoints (`/api/v1`)

| Method | Path | Purpose | Auth |
|---|---|---|---|
| `GET` | `/health` | Readiness & DB connectivity check | Public (no secrets) |
| `GET` | `/profile` | Retrieve current user's profile (`200` or `404 RESOURCE_NOT_FOUND`) | Required |
| `PUT` | `/profile` | Create/update current user's unique `username` & `display_name` | Required |
| `POST` | `/reports/analyze` | Validate/sanitize uploaded image + run AI analysis (returns draft `report_id` + AI result) | Required |
| `POST` | `/reports` | Confirm/correct category & description, finalize submission (`idempotency_key`), trigger clustering/risk/alerts | Required |
| `GET` | `/reports/{report_id}` | Retrieve report details (owner sees own status/location; non-owner sees public-safe fields + signed image URL) | Required |
| `PATCH` | `/reports/{report_id}` | Update allowed owner-editable fields before finalization | Required (Owner) |
| `GET` | `/reports/nearby` | Retrieve paginated public-safe reports near a bounding box / point | Required |
| `GET` | `/map/features` | Retrieve public-safe individual report markers and eligible hotspot/risk-zone features for viewport + filters | Required |
| `GET` | `/hotspots/{hotspot_id}` | Retrieve hotspot extent, contributing report IDs, deterministic priority, rationale, and limitations | Required |
| `GET` | `/alerts` | Retrieve current user's in-app alert inbox | Required |
| `PATCH` | `/alerts/{alert_id}/read` | Mark an in-app alert as `read` | Required (Owner) |
| `GET` | `/alerts/preferences` | Retrieve current user's opt-in alert preferences (or defaults if unset) | Required |
| `PATCH` | `/alerts/preferences` | Update opt-in `alerts_enabled`, `home_location_approx`, `radius_m`, `categories` | Required |
| `POST` | `/reports/{report_id}/verify` | NGO/reviewer human verification (`verified` / `rejected` / `needs_more_info`) | Required (NGO/Reviewer) |
| `GET` | `/cleanups` | List public-safe NGO cleanup opportunities & remediation status | Required |
| `GET` | `/cleanups/{project_id}` | Retrieve cleanup opportunity details, safety/role terms & funding status | Required |
| `POST` | `/cleanups` | Approved NGO proposes cleanup project for a verified cluster | Required (Approved NGO) |
| `POST` | `/cleanups/{project_id}/approve-funding` | Independent reviewer/admin approves project budget (`approved_by != created_by`) | Required (Reviewer/Admin) |
| `POST` | `/cleanups/{project_id}/apply` | Citizen registers (`paid` or `volunteer_unpaid`; original reporter blocked from `paid`) | Required |
| `PATCH` | `/cleanups/{project_id}/applications/{app_id}` | NGO coordinator selects/confirms participants | Required (NGO Coordinator) |
| `POST` | `/cleanups/{project_id}/attendance` | NGO supervisor records verified attendance & role-based compensation status | Required (NGO Supervisor) |
| `POST` | `/cleanups/{project_id}/complete` | Record waste handover, completion evidence & trigger reassessment-needed state | Required (NGO Supervisor) |
| `GET` | `/profile/dashboard` | Retrieve full user dashboard (stats, badges, My Reports, NGO history, active restriction) | Required |
| `POST` | `/profile/avatar` | Upload/replace square-cropped profile avatar (`avatars/{user_id}/...`, gallery allowed here only) | Required |
| `DELETE` | `/profile/avatar` | Remove user's profile avatar from storage and profile | Required |
| `POST` | `/profile/delete` | Reauthenticate, cancel upcoming cleanups, anonymize tombstones & delete auth account | Required |
| `POST` | `/cleanups/{project_id}/cancel` | Cancel user's cleanup application before `cancellation_deadline` without penalty | Required |
| `POST` | `/cleanups/{project_id}/no-show` | NGO supervisor submits no-show allegation (does not auto-restrict) | Required (NGO Supervisor) |
| `POST` | `/moderation/no-shows/{allegation_id}/decide` | Independent reviewer/admin confirms or rejects no-show (30d/60d/90d policy) | Required (Reviewer/Admin) |
| `POST` | `/restrictions/{restriction_id}/appeal` | Restricted user submits appeal against active restriction | Required (Owner) |
| `POST` | `/moderation/appeals/{appeal_id}/decide` | Independent reviewer/admin approves (overturns restriction) or rejects appeal | Required (Reviewer/Admin) |

## 3. Key Request & Response Contracts

### 3.1 `POST /api/v1/reports/analyze` (`multipart/form-data`)
- **Inputs:** `image` (JPEG/PNG/WebP file, magic-byte & Pillow-decodability checked, max size from config), `latitude` (`-90..90`), `longitude` (`-180..180`), `location_source` (`gps` | `manual_approximate`), `location_accuracy_m` (optional), `observed_at` (ISO-8601 UTC), `idempotency_key` (UUID/string).
- **Flutter Capture Policy (`TASK-007`):** Production Flutter reporting must use an in-app camera capture interface with preview and direct capture (no gallery picker for public submissions; gallery fixtures allowed only in isolated dev/automated tests). Camera-only UI is not cryptographic proof of liveness; backend never trusts EXIF or client `capture_source` as authenticity proof.
- **Behavior:** Strips EXIF GPS while preserving color, runs layered duplicate detection (`DUPLICATE_REPORT`, `IMAGE_REUSE_SUSPECTED`, `POSSIBLE_DUPLICATE`) before Groq/Storage, stores sanitized image in private Supabase Storage, creates/reuses draft report (`awaiting_user_review` on success, `processing_failed` on recoverable AI failure), runs `AI_WORKFLOW.md` graph (`qwen/qwen3.8-27b`, 1 call).
- **Response (`200 OK`):**
```json
{
  "report_id": "uuid",
  "status": "awaiting_user_review",
  "analysis": {
    "schema_version": "1",
    "classification_status": "classified",
    "observations": [
      {
        "category": "stagnant_water",
        "description": "Visible standing water pooling near a roadside drain",
        "visual_evidence": ["standing water visible near drain grate"],
        "uncertainty": "Image does not establish whether larvae or pathogens are present"
      }
    ],
    "limitations": [
      "No disease, pathogen, or outbreak can be confirmed from this photograph"
    ]
  }
}
```

### 3.2 `POST /api/v1/reports` (`application/json`)
- **Request:**
```json
{
  "report_id": "uuid",
  "idempotency_key": "client-uuid",
  "category": "stagnant_water",
  "user_description": "Water has been pooling here for two days",
  "latitude": 19.076,
  "longitude": 72.8777,
  "location_source": "gps",
  "observed_at": "2026-12-06T05:30:00Z"
}
```
- **Behavior:** Idempotent on `(user_id, idempotency_key)`. Transitions `report` to `submitted`, computes `location_public`, persists `report_status_events`, runs PostGIS proximity query (`ST_DWithin`) + deterministic clustering/risk rules (`incident_clusters`, `risk_assessments`), and creates in-app `notifications` for opted-in eligible users if alert thresholds are met.
- **Response (`201 Created` or `200 OK` on idempotent replay):**
```json
{
  "id": "uuid",
  "status": "submitted",
  "category": "stagnant_water",
  "public_location": { "latitude": 19.08, "longitude": 72.88 },
  "observed_at": "2026-12-06T05:30:00Z",
  "created_at": "2026-12-06T05:31:05Z",
  "cluster_id": "uuid-or-null"
}
```

### 3.3 `GET /api/v1/map/features`
- **Query Params:** `min_lat`, `min_lng`, `max_lat`, `max_lng` (required, bounded max viewport span), `categories` (optional comma-separated `hazard_category`), `priorities` (optional comma-separated `risk_priority`), `hours` (optional positive int window), `limit` (bounded, e.g. max 200).
- **Response (`200 OK`):**
  - Returns `data` containing two distinct `feature_type` shapes (`report` and `hotspot`), **only** from dynamic DB queries (`D-007`).
  - `hotspot` items include `id`, `feature_type: "hotspot"`, `public_location`, `extent_radius_m`, `priority` (`low` | `moderate` | `high` | `insufficient_evidence`), `report_count`, `categories`, `last_updated_at`, `is_inferred_zone: true`.
  - `report` items include `id`, `feature_type: "report"`, `public_location`, `category`, `status`, `observed_at`.
  - `meta`: `{ "generated_at": "...", "is_stale": false }`.
