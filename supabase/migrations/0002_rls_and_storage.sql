-- EnviroWatch Row-Level Security & Private Storage (TASK-003)
--
-- Security Boundary Note:
-- 1. Supabase Data API (PostgREST) uses anon/authenticated JWTs and enforces RLS via auth.uid().
--    PostgreSQL RLS is row-level (not column-level), so exposing SELECT on public.reports
--    to client roles would expose location_exact. Therefore, public.reports, public.report_media,
--    public.ai_analyses, and public.report_status_events are DEFAULT-DENY for client Data APIs.
-- 2. FastAPI connects via server-side asyncpg credentials, which do NOT propagate end-user JWT
--    claims to auth.uid(). FastAPI must enforce ownership and public-DTO projection explicitly
--    in backend service/repository queries (e.g., filtering by verified user_id from JWT sub).

ALTER TABLE public.profiles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.reports ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_media ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ai_analyses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_status_events ENABLE ROW LEVEL SECURITY;

-- Owner-only policies for public.profiles (contains no email or location_exact).
DROP POLICY IF EXISTS profiles_select_own ON public.profiles;
CREATE POLICY profiles_select_own
    ON public.profiles
    FOR SELECT
    TO authenticated
    USING ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS profiles_insert_own ON public.profiles;
CREATE POLICY profiles_insert_own
    ON public.profiles
    FOR INSERT
    TO authenticated
    WITH CHECK ((SELECT auth.uid()) = user_id);

DROP POLICY IF EXISTS profiles_update_own ON public.profiles;
CREATE POLICY profiles_update_own
    ON public.profiles
    FOR UPDATE
    TO authenticated
    USING ((SELECT auth.uid()) = user_id)
    WITH CHECK ((SELECT auth.uid()) = user_id);

-- Private storage bucket for uploaded report images (no public or client-direct SELECT access).
INSERT INTO storage.buckets (id, name, public)
VALUES ('report-media', 'report-media', false)
ON CONFLICT (id) DO NOTHING;
