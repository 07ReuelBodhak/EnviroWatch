-- EnviroWatch MVP Database Foundation (TASK-003)
-- Target: Supabase PostgreSQL + PostGIS (India-wide coverage, D-006 / D-007)
-- All database and PostGIS references are explicitly schema-qualified to avoid
-- reliance on session-level search_path state under Supavisor transaction pooling.

CREATE SCHEMA IF NOT EXISTS extensions;

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA extensions;
CREATE EXTENSION IF NOT EXISTS postgis WITH SCHEMA extensions;

CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.updated_at = pg_catalog.now();
    RETURN NEW;
END;
$$;

-- Public-safe user profile linked to Supabase Auth user ID (no email stored).
CREATE TABLE IF NOT EXISTS public.profiles (
    user_id uuid PRIMARY KEY REFERENCES auth.users (id),
    username text NOT NULL UNIQUE CHECK (char_length(username) BETWEEN 3 AND 32),
    display_name text,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- Citizen environmental hazard reports (exact GPS private; public point generalized).
CREATE TABLE IF NOT EXISTS public.reports (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    idempotency_key text NOT NULL CHECK (char_length(idempotency_key) > 0),
    category text NOT NULL CHECK (
        category IN (
            'garbage_accumulation',
            'dead_animal',
            'stagnant_water',
            'open_sewage',
            'open_waste_burning',
            'other_uncertain'
        )
    ),
    user_description text CHECK (user_description IS NULL OR char_length(user_description) <= 2000),
    status text NOT NULL CHECK (
        status IN (
            'upload_pending',
            'uploaded',
            'analysis_pending',
            'awaiting_user_review',
            'submitted',
            'processing_failed',
            'rejected_by_validation'
        )
    ),
    location_exact extensions.geography(Point, 4326) NOT NULL,
    location_public extensions.geography(Point, 4326) NOT NULL,
    location_source text NOT NULL CHECK (location_source IN ('gps', 'manual_approximate')),
    location_accuracy_m double precision CHECK (location_accuracy_m IS NULL OR location_accuracy_m >= 0),
    observed_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT uq_reports_user_idempotency UNIQUE (user_id, idempotency_key)
);

CREATE INDEX IF NOT EXISTS idx_reports_location_exact_gist
    ON public.reports USING GIST (location_exact);

CREATE INDEX IF NOT EXISTS idx_reports_location_public_gist
    ON public.reports USING GIST (location_public);

CREATE INDEX IF NOT EXISTS idx_reports_status_category_created
    ON public.reports (status, category, created_at DESC);

CREATE INDEX IF NOT EXISTS idx_reports_user_created
    ON public.reports (user_id, created_at DESC);

DROP TRIGGER IF EXISTS trg_reports_set_updated_at ON public.reports;
CREATE TRIGGER trg_reports_set_updated_at
    BEFORE UPDATE ON public.reports
    FOR EACH ROW
    EXECUTE FUNCTION public.set_updated_at();

-- Sanitized media metadata stored in private Supabase Storage.
CREATE TABLE IF NOT EXISTS public.report_media (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    report_id uuid NOT NULL REFERENCES public.reports (id) ON DELETE CASCADE,
    storage_path text NOT NULL,
    mime_type text NOT NULL,
    file_size_bytes integer NOT NULL CHECK (file_size_bytes > 0),
    content_hash text NOT NULL,
    exif_stripped boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_report_media_report_id
    ON public.report_media (report_id);

-- Versioned AI analysis results validated before persistence.
CREATE TABLE IF NOT EXISTS public.ai_analyses (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    report_id uuid NOT NULL REFERENCES public.reports (id) ON DELETE CASCADE,
    model_id text NOT NULL,
    prompt_version text NOT NULL,
    schema_version text NOT NULL,
    classification_status text NOT NULL CHECK (
        classification_status IN (
            'classified',
            'uncertain',
            'not_enough_visual_evidence',
            'failed'
        )
    ),
    result_json jsonb NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_ai_analyses_report_id
    ON public.ai_analyses (report_id);

-- Audit trail of report status transitions.
CREATE TABLE IF NOT EXISTS public.report_status_events (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    report_id uuid NOT NULL REFERENCES public.reports (id) ON DELETE CASCADE,
    from_status text,
    to_status text NOT NULL,
    actor_id uuid,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_report_status_events_report_id
    ON public.report_status_events (report_id, created_at DESC);
