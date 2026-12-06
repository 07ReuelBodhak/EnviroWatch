-- EnviroWatch Image Fingerprints & Duplicate-Upload Reservations (TASK-005)
-- Target: Supabase PostgreSQL + PostGIS
-- All database and PostGIS references are explicitly schema-qualified to avoid
-- reliance on session-level search_path state under Supavisor transaction pooling.

-- Per-report image hashes and exact location for duplicate/reuse detection.
-- NOTE: Do NOT add a global UNIQUE constraint on original_sha256 or
-- canonical_pixel_sha256; cross-location reuse is detected and enforced by
-- application policy rather than rejected at insert time.
CREATE TABLE IF NOT EXISTS public.image_fingerprints (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    report_id uuid NOT NULL UNIQUE REFERENCES public.reports (id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    original_sha256 text NOT NULL,
    canonical_pixel_sha256 text NOT NULL,
    phash text NOT NULL,
    crop_resistant_hash text,
    location_exact extensions.geography(Point, 4326) NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_image_fingerprints_original_sha256
    ON public.image_fingerprints (original_sha256);

CREATE INDEX IF NOT EXISTS idx_image_fingerprints_canonical_sha256
    ON public.image_fingerprints (canonical_pixel_sha256);

CREATE INDEX IF NOT EXISTS idx_image_fingerprints_phash
    ON public.image_fingerprints (phash);

CREATE INDEX IF NOT EXISTS idx_image_fingerprints_created_at
    ON public.image_fingerprints (created_at DESC);

CREATE INDEX IF NOT EXISTS idx_image_fingerprints_location_exact_gist
    ON public.image_fingerprints USING GIST (location_exact);

-- Short-lived reservation lock table so concurrent duplicate uploads do not
-- both invoke Groq without holding a long-lived DB connection/transaction.
CREATE TABLE IF NOT EXISTS public.image_fingerprint_reservations (
    fingerprint_key text PRIMARY KEY,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    expires_at timestamptz NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_image_fingerprint_reservations_expires_at
    ON public.image_fingerprint_reservations (expires_at);

-- Default-deny RLS for client Data APIs (no policies for anon or authenticated;
-- backend-only access via server-side credentials).
ALTER TABLE public.image_fingerprints ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.image_fingerprint_reservations ENABLE ROW LEVEL SECURITY;
