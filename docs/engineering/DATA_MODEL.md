# Data Model

Status: **PROPOSED FOR APPROVAL (`ARCH-001`)** — Aligned with `docs/srs.pdf` (Section 8, pp. 13–14), `ARCHITECTURE.md`, and Decisions `D-006`..`D-008`.

> **Rules:** PostgreSQL + PostGIS (via Supabase) is the single source of truth. All schema changes live in version-controlled SQL migrations (`supabase/migrations/`). Exact GPS coordinates (`location_exact`) are private and never exposed on public endpoints (`NFR-PRIV-001`). No hardcoded seed reports or city-specific tables (`D-006`, `D-007`).

## 1. Shared Enums & Statuses

- **`hazard_category`** (`FR-REPORT-009`):
  - `garbage_accumulation`
  - `dead_animal`
  - `stagnant_water`
  - `open_sewage`
  - `open_waste_burning`
  - `other_uncertain`
- **`report_status`** (`FR-REPORT-013`, SRS p. 5):
  - Server-persisted statuses: `upload_pending`, `uploaded`, `analysis_pending`, `awaiting_user_review`, `submitted`, `processing_failed`, `rejected_by_validation`
  - Client-only local SQLite status: `draft_local` (never persisted as `submitted` until server acknowledges)
- **`risk_priority`** (`ASM-006`, `FR-RISK-008`, `D-007`):
  - `low`, `moderate`, `high`, `insufficient_evidence`
- **`cluster_status`**:
  - `candidate` (below hotspot threshold), `active` (meets hotspot threshold), `stale` (expired/no recent reports)

## 2. Core PostgreSQL + PostGIS Tables (Minimal MVP Schema)

### 2.1 `profiles`
- `user_id` (`uuid`, PK, references `auth.users(id)`)
- `username` (`text`, `UNIQUE`, `NOT NULL`, validated length/chars)
- `display_name` (`text`, nullable)
- `created_at` (`timestamptz`, `NOT NULL`, default `now()`)
- *Privacy:* Email is **never** stored here or returned in public report/map DTOs (`FR-AUTH-007`).

### 2.2 `reports`
- `id` (`uuid`, PK, default `gen_random_uuid()`)
- `user_id` (`uuid`, `NOT NULL`, references `profiles(user_id)`)
- `idempotency_key` (`text`, `NOT NULL`, `UNIQUE (user_id, idempotency_key)`) — prevents duplicate retries (`FR-REPORT-014`, `FR-CLUSTER-005`)
- `category` (`text`, `NOT NULL`, check in `hazard_category`)
- `user_description` (`text`, nullable, max length enforced)
- `status` (`text`, `NOT NULL`, check in server `report_status`)
- `location_exact` (`geography(Point, 4326)`, `NOT NULL`) — private exact GPS or user-confirmed manual point
- `location_public` (`geography(Point, 4326)`, `NOT NULL`) — generalized public coordinate (`TD-003`)
- `location_source` (`text`, `NOT NULL`: `gps` | `manual_approximate`)
- `location_accuracy_m` (`double precision`, nullable)
- `observed_at` (`timestamptz`, `NOT NULL`) — original client observation timestamp
- `created_at` (`timestamptz`, `NOT NULL`, default `now()`) — server receipt timestamp (`AC-REPORT`)
- `updated_at` (`timestamptz`, `NOT NULL`, default `now()`)
- *Indexes:* `GiST(location_exact)`, `GiST(location_public)`, `(status, category, created_at DESC)`, `(user_id, created_at DESC)`.

### 2.3 `report_media`
- `id` (`uuid`, PK, default `gen_random_uuid()`)
- `report_id` (`uuid`, `NOT NULL`, references `reports(id) ON DELETE CASCADE`)
- `storage_path` (`text`, `NOT NULL`) — private Supabase Storage bucket path
- `mime_type` (`text`, `NOT NULL`)
- `file_size_bytes` (`integer`, `NOT NULL`)
- `content_hash` (`text`, `NOT NULL`) — SHA-256 of sanitized image
- `exif_stripped` (`boolean`, `NOT NULL`, default `true`)
- `created_at` (`timestamptz`, `NOT NULL`, default `now()`)

### 2.4 `ai_analyses`
- `id` (`uuid`, PK, default `gen_random_uuid()`)
- `report_id` (`uuid`, `NOT NULL`, references `reports(id) ON DELETE CASCADE`)
- `model_id` (`text`, `NOT NULL`)
- `prompt_version` (`text`, `NOT NULL`)
- `schema_version` (`text`, `NOT NULL`)
- `classification_status` (`text`, `NOT NULL`: `classified` | `uncertain` | `not_enough_visual_evidence` | `failed`)
- `result_json` (`jsonb`, `NOT NULL`) — validated Pydantic AI response payload
- `created_at` (`timestamptz`, `NOT NULL`, default `now()`)

### 2.5 `incident_clusters` & `cluster_reports`
- **`incident_clusters`:**
  - `id` (`uuid`, PK, default `gen_random_uuid()`)
  - `status` (`text`, `NOT NULL`: `candidate` | `active` | `stale`)
  - `primary_category` (`text`, `NOT NULL`)
  - `center_public` (`geography(Point, 4326)`, `NOT NULL`) — generalized cluster center (`NFR-PRIV-001`)
  - `extent_radius_m` (`integer`, `NOT NULL`)
  - `report_count` (`integer`, `NOT NULL`)
  - `distinct_user_count` (`integer`, `NOT NULL`)
  - `started_at` (`timestamptz`, `NOT NULL`)
  - `last_observed_at` (`timestamptz`, `NOT NULL`)
  - `rule_version` (`text`, `NOT NULL`)
  - `updated_at` (`timestamptz`, `NOT NULL`, default `now()`)
  - *Index:* `GiST(center_public)`, `(status, last_observed_at DESC)`.
- **`cluster_reports`:** (many-to-many traceability `FR-CLUSTER-007`)
  - `cluster_id` (`uuid`, references `incident_clusters(id) ON DELETE CASCADE`)
  - `report_id` (`uuid`, references `reports(id) ON DELETE CASCADE`)
  - `relationship_reason` (`text`, `NOT NULL`)
  - PK `(cluster_id, report_id)`

### 2.6 `risk_assessments`
- `id` (`uuid`, PK, default `gen_random_uuid()`)
- `cluster_id` (`uuid`, `NOT NULL`, references `incident_clusters(id) ON DELETE CASCADE`)
- `priority` (`text`, `NOT NULL`, check in `risk_priority`)
- `rationale` (`text`, `NOT NULL`)
- `evidence_json` (`jsonb`, `NOT NULL`) — contributing report IDs, observed facts, plausible exposure pathways
- `limitations` (`jsonb`, `NOT NULL`) — explicit uncertainty & non-diagnostic caveats (`FR-RISK-005`, `FR-RISK-007`)
- `rule_version` (`text`, `NOT NULL`)
- `is_current` (`boolean`, `NOT NULL`, default `true`)
- `created_at` (`timestamptz`, `NOT NULL`, default `now()`)

### 2.7 `notifications` & `notification_preferences`
- **`notification_preferences`:**
  - `user_id` (`uuid`, PK, references `profiles(user_id) ON DELETE CASCADE`)
  - `alerts_enabled` (`boolean`, `NOT NULL`, default `false`) — explicit opt-in (`FR-ALERT-002`)
  - `home_location_approx` (`geography(Point, 4326)`, nullable)
  - `radius_m` (`integer`, `NOT NULL`, default `2000`)
  - `categories` (`jsonb`, `NOT NULL`, default `'[]'`) — empty means all categories when opted in
  - `updated_at` (`timestamptz`, `NOT NULL`, default `now()`)
- **`notifications`:**
  - `id` (`uuid`, PK, default `gen_random_uuid()`)
  - `user_id` (`uuid`, `NOT NULL`, references `profiles(user_id) ON DELETE CASCADE`)
  - `assessment_id` (`uuid`, `NOT NULL`, references `risk_assessments(id) ON DELETE CASCADE`)
  - `cluster_id` (`uuid`, `NOT NULL`, references `incident_clusters(id) ON DELETE CASCADE`)
  - `title` (`text`, `NOT NULL`)
  - `body` (`text`, `NOT NULL`) — cautious non-diagnostic copy (`FR-ALERT-004`)
  - `status` (`text`, `NOT NULL`: `unread` | `read`)
  - `created_at` (`timestamptz`, `NOT NULL`, default `now()`)
  - `read_at` (`timestamptz`, nullable)
  - *Suppression index:* `(user_id, cluster_id, assessment_id)` + time-window check (`FR-ALERT-007`).

### 2.8 `report_status_events` (Audit Trail)
- `id` (`uuid`, PK, default `gen_random_uuid()`)
- `report_id` (`uuid`, `NOT NULL`, references `reports(id) ON DELETE CASCADE`)
- `from_status` (`text`, nullable)
- `to_status` (`text`, `NOT NULL`)
- `actor_id` (`uuid`, nullable)
- `created_at` (`timestamptz`, `NOT NULL`, default `now()`)

### 2.9 `image_fingerprints` & `image_fingerprint_reservations` (`0004_image_fingerprints.sql`)
- **`image_fingerprints`:**
  - `id` (`uuid`, PK, default `extensions.gen_random_uuid()`)
  - `report_id` (`uuid`, `UNIQUE`, `NOT NULL`, references `reports(id) ON DELETE CASCADE`)
  - `user_id` (`uuid`, `NOT NULL`, references `profiles(user_id) ON DELETE RESTRICT`)
  - `original_sha256` (`text`, `NOT NULL`), `canonical_pixel_sha256` (`text`, `NOT NULL`), `phash` (`text`, `NOT NULL`), `crop_resistant_hash` (`text`, nullable)
  - `location_exact` (`extensions.geography(Point, 4326)`, `NOT NULL`) — private exact location for same-location vs cross-location reuse checks
  - `created_at` (`timestamptz`, `NOT NULL`, default `now()`)
  - *Policy:* Default-deny RLS; no global `UNIQUE` on `original_sha256` or `canonical_pixel_sha256` so cross-location reuse can be detected and surfaced.
- **`image_fingerprint_reservations`:**
  - `fingerprint_key` (`text`, PK), `user_id` (`uuid`, `NOT NULL`, references `profiles(user_id) ON DELETE CASCADE`), `expires_at` (`timestamptz`, `NOT NULL`), `created_at` (`timestamptz`, `NOT NULL`, default `now()`) — short-lived concurrency guard released outside Groq/Storage calls; default-deny RLS.

### 2.10 Reportability, Human Verification & NGO Cleanup Tables (`0005_reportability_and_ngo_cleanups.sql`, `D-014`)
- **Extensions to `reports` & `incident_clusters`:**
  - `reports.status` adds `not_reportable`, `pending_human_review`, `verified`, `rejected`, `cleanup_in_progress`, `resolved`; adds `reportability`, `hazard_certainty`, `ai_confidence`, `environmental_severity`, `requires_human_review`.
  - `incident_clusters.status` adds `ngo_approved`, `cleanup_in_progress`, `resolved`, `reassessment_needed`; adds `remediation_status` (`open`, `verified`, `cleanup_proposed`, `funded`, `in_progress`, `completed_pending_reassessment`, `resolved`).
- **`user_roles` (`user_id`, `role`):** `citizen | ngo_staff | reviewer | admin` (default-deny client writes).
- **`ngo_partners` & `ngo_members`:** Approved NGO identities (`verification_status`: `pending | approved | suspended`, `approved_by`, `approved_at`) and coordinator/supervisor memberships.
- **`report_verifications`:** `id`, `report_id`, `reviewer_user_id`, `ngo_id`, `decision` (`verified | rejected | needs_more_info`), `inspection_notes`, `created_at`.
- **`cleanup_projects`:** `id`, `cluster_id`, `ngo_id`, `created_by`, `title`, `location_public`, `scheduled_start`, `scheduled_end`, `safety_requirements`, `participant_roles_json`, `budget_inr`, `funding_status` (`proposed | approved | funded | rejected | closed`), `approved_by`, `approved_at`, `project_status` (`draft | open_for_registration | in_progress | completed | cancelled`). Enforces `CHECK (approved_by IS DISTINCT FROM created_by)` (no NGO self-approval) and partial `UNIQUE (cluster_id)` on active/funded projects (no duplicate funded cleanups).
- **`cleanup_applications`:** `id`, `project_id`, `user_id`, `role_name`, `participation_type` (`paid | volunteer_unpaid`), `status` (`applied | selected | rejected | withdrawn`), `is_original_reporter`. Enforces `CHECK (NOT (is_original_reporter AND participation_type = 'paid'))` (original reporter excluded from paid cleanup on their own reported incident).
- **`cleanup_attendance_records` & `cleanup_completion_records`:** Supervisor-verified check-in/out, role/shift `compensation_status` (`not_applicable | pending_payout | paid_verified` — off-app payout execution, auditable in DB), `waste_handover_summary`, `after_media_storage_path`, and `reassessment_status` (`pending_fresh_evidence | reassessed`). No user wallet or pay-per-report/kg/bag fields.

### 2.11 Profile Dashboard, Badges, No-Show Restrictions & Account Deletion (`0006_profile_badges_restrictions_deletion.sql`, `D-015`)
- **`public.profiles` updates:** Drop `profiles_user_id_fkey` (`auth.users`) so anonymized tombstones (`is_deleted`, `deleted_at`, `avatar_storage_path`) preserve environmental/financial audit integrity after `auth.users` deletion.
- **`public.badge_definitions` & `public.user_badges`:** Central non-monetary recognition catalog (`reporting`, `cleanup`, `training`) and user awards (`UNIQUE (user_id, badge_code)`, `earned_at`, `evidence_ref`, `revoked_at`); default-deny RLS (backend-only awards/recalculation).
- **`public.cleanup_applications` & `public.cleanup_attendance_records` updates:** Add `cancellation_deadline`, `cancelled_at`, expanded statuses (`accepted`, `confirmed`, `attended`, `completed`, `no_show`, `cancelled`), and `training_code`.
- **`public.no_show_allegations`, `public.account_restrictions`, `public.restriction_appeals`:** `UNIQUE (application_id)` on allegations; NGO allegation (`alleged`) never auto-restricts; independent reviewer confirmation drives rolling 12-month progressive temporary restrictions (`30d` / `60d` / `90d` + `manual_review_required`, no permanent auto-ban); full appeal audit trail.
- **`public.account_deletion_audit`:** Idempotent deletion/anonymization audit record.

## 3. Row-Level Security (RLS) & Storage Policy

- All report, cluster, assessment, and alert operations go through FastAPI (using server-side DB credentials).
- RLS is **enabled on all tables** so direct Supabase Data API access with the client `anon` key cannot read `location_exact`, other users' private records, or `report_media` paths.
- `profiles` allows authenticated owner read/update of own row; `notifications` / `notification_preferences` allow owner read/update only if direct client reads are used.
- `report_media` objects live in a **private** Supabase Storage bucket; authorized views receive short-lived signed URLs generated by FastAPI (`NFR-PRIV-001`, SRS 11.3).

## 4. Flutter Local SQLite Store (Offline Drafts & Cache)

Minimal local tables in `sqflite` (`NFR-OFFLINE-001..003`):
- `local_drafts` (`local_id`, `idempotency_key`, `image_local_path`, `category`, `description`, `latitude`, `longitude`, `location_source`, `observed_at`, `sync_status`, `last_error`, `updated_at`)
- `cached_map_features` (`feature_id`, `feature_type`, `payload_json`, `cached_at`) — renders cached map state offline with visible stale timestamp (`FR-MAP-011`, `NFR-OFFLINE-002`).
