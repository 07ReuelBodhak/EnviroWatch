-- EnviroWatch Profile Dashboard, Badges, No-Show Restrictions & Account Deletion (TASK-013, D-015)
-- Target: Supabase PostgreSQL + PostGIS
-- All database references are explicitly schema-qualified to avoid reliance on
-- session-level search_path state under Supavisor transaction pooling.

-- 1. Profile tombstones and avatar storage path.
-- Drop auth.users FK so anonymized profile rows survive auth.users deletion
-- while preserving reports and cleanup_projects foreign-key integrity.
ALTER TABLE public.profiles
    DROP CONSTRAINT IF EXISTS profiles_user_id_fkey;

ALTER TABLE public.profiles
    ADD COLUMN IF NOT EXISTS avatar_storage_path text,
    ADD COLUMN IF NOT EXISTS is_deleted boolean NOT NULL DEFAULT false,
    ADD COLUMN IF NOT EXISTS deleted_at timestamptz;

-- 2. Central non-monetary badge catalog and idempotent seed data.
CREATE TABLE IF NOT EXISTS public.badge_definitions (
    code text PRIMARY KEY,
    category text NOT NULL CHECK (category IN ('reporting', 'cleanup', 'training')),
    title text NOT NULL,
    description text NOT NULL,
    milestone_count integer NOT NULL CHECK (milestone_count > 0),
    is_active boolean NOT NULL DEFAULT true,
    created_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.badge_definitions (code, category, title, description, milestone_count)
VALUES
    ('first_observer', 'reporting', 'First Observer', 'Submitted your first verified environmental hazard report.', 1),
    ('community_watcher', 'reporting', 'Community Watcher', 'Submitted 5 verified environmental hazard reports.', 5),
    ('environmental_sentinel', 'reporting', 'Environmental Sentinel', 'Submitted 10 verified environmental hazard reports.', 10),
    ('neighbourhood_guardian', 'reporting', 'Neighbourhood Guardian', 'Submitted 25 verified environmental hazard reports.', 25),
    ('eco_advocate', 'reporting', 'Eco Advocate', 'Submitted 50 verified environmental hazard reports.', 50),
    ('eco_champion', 'reporting', 'Eco Champion', 'Submitted 100 verified environmental hazard reports.', 100),
    ('first_responder', 'cleanup', 'First Responder', 'Completed your first verified community cleanup.', 1),
    ('community_helper', 'cleanup', 'Community Helper', 'Completed 5 verified community cleanups.', 5),
    ('cleanup_champion', 'cleanup', 'Cleanup Champion', 'Completed 10 verified community cleanups.', 10),
    ('eco_leader', 'cleanup', 'Eco Leader', 'Completed 25 verified community cleanups.', 25),
    ('environmental_safety_trained', 'training', 'Environmental Safety Trained', 'Completed environmental safety training for cleanup participation.', 1),
    ('waste_segregation_learner', 'training', 'Waste Segregation Learner', 'Completed waste segregation training for cleanup participation.', 1),
    ('community_cleanup_contributor', 'training', 'Community Cleanup Contributor', 'Completed community cleanup orientation and safety training.', 1)
ON CONFLICT (code) DO NOTHING;

-- 3. User-earned badges (backend-only awards/recalculation).
CREATE TABLE IF NOT EXISTS public.user_badges (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    badge_code text NOT NULL REFERENCES public.badge_definitions (code) ON DELETE RESTRICT,
    earned_at timestamptz NOT NULL DEFAULT now(),
    evidence_ref jsonb NOT NULL DEFAULT '{}'::jsonb,
    revoked_at timestamptz,
    UNIQUE (user_id, badge_code)
);

CREATE INDEX IF NOT EXISTS idx_user_badges_user_revoked_earned
    ON public.user_badges (user_id, revoked_at, earned_at DESC);

-- 4. Cleanup application lifecycle & attendance training linkage.
ALTER TABLE public.cleanup_applications
    DROP CONSTRAINT IF EXISTS cleanup_applications_status_check;

ALTER TABLE public.cleanup_applications
    ADD CONSTRAINT cleanup_applications_status_check CHECK (
        status IN (
            'applied',
            'accepted',
            'confirmed',
            'selected',
            'attended',
            'completed',
            'no_show',
            'cancelled',
            'rejected',
            'withdrawn'
        )
    );

ALTER TABLE public.cleanup_applications
    ADD COLUMN IF NOT EXISTS cancellation_deadline timestamptz,
    ADD COLUMN IF NOT EXISTS cancelled_at timestamptz;

ALTER TABLE public.cleanup_attendance_records
    ADD COLUMN IF NOT EXISTS training_code text REFERENCES public.badge_definitions (code) ON DELETE SET NULL;

-- 5. No-show allegations (NGO allegation never auto-restricts; requires independent review).
CREATE TABLE IF NOT EXISTS public.no_show_allegations (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    application_id uuid NOT NULL UNIQUE REFERENCES public.cleanup_applications (id) ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES public.cleanup_projects (id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    ngo_id uuid NOT NULL REFERENCES public.ngo_partners (id) ON DELETE RESTRICT,
    reported_by uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    reason text NOT NULL,
    evidence_summary text NOT NULL,
    status text NOT NULL DEFAULT 'alleged' CHECK (
        status IN ('alleged', 'confirmed', 'rejected', 'overturned')
    ),
    reviewed_by uuid REFERENCES public.profiles (user_id),
    reviewed_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_no_show_allegations_user_status_created
    ON public.no_show_allegations (user_id, status, created_at DESC);

-- 6. Progressive temporary account restrictions (rolling 12-month window; no permanent auto-ban).
CREATE TABLE IF NOT EXISTS public.account_restrictions (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    allegation_id uuid REFERENCES public.no_show_allegations (id) ON DELETE SET NULL,
    violation_number integer NOT NULL CHECK (violation_number >= 1),
    reason text NOT NULL,
    restricted_from timestamptz NOT NULL DEFAULT now(),
    restricted_until timestamptz NOT NULL,
    manual_review_required boolean NOT NULL DEFAULT false,
    status text NOT NULL DEFAULT 'active' CHECK (
        status IN ('active', 'expired', 'overturned')
    ),
    overturned_by uuid REFERENCES public.profiles (user_id),
    overturned_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now(),
    CHECK (restricted_until > restricted_from)
);

CREATE INDEX IF NOT EXISTS idx_account_restrictions_user_status_until
    ON public.account_restrictions (user_id, status, restricted_until DESC);

-- 7. Restriction appeal audit trail.
CREATE TABLE IF NOT EXISTS public.restriction_appeals (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    restriction_id uuid NOT NULL REFERENCES public.account_restrictions (id) ON DELETE CASCADE,
    allegation_id uuid REFERENCES public.no_show_allegations (id) ON DELETE SET NULL,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    appeal_reason text NOT NULL,
    status text NOT NULL DEFAULT 'submitted' CHECK (
        status IN ('submitted', 'approved', 'rejected')
    ),
    reviewed_by uuid REFERENCES public.profiles (user_id),
    reviewer_notes text,
    reviewed_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- 8. Idempotent account deletion & anonymization audit record.
CREATE TABLE IF NOT EXISTS public.account_deletion_audit (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    user_id uuid NOT NULL UNIQUE REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    anonymized_username text NOT NULL,
    auth_deleted boolean NOT NULL DEFAULT false,
    avatar_deleted boolean NOT NULL DEFAULT false,
    deleted_at timestamptz NOT NULL DEFAULT now()
);

-- 9. Default-deny RLS on all new tables (no policies for anon or authenticated;
-- backend-only access via server-side credentials).
ALTER TABLE public.badge_definitions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_badges ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.no_show_allegations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.account_restrictions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.restriction_appeals ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.account_deletion_audit ENABLE ROW LEVEL SECURITY;
