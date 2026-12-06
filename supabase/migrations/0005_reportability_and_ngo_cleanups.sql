-- EnviroWatch Reportability, Human Verification & NGO Cleanups (TASK-009)
-- Target: Supabase PostgreSQL + PostGIS
-- All database and PostGIS references are explicitly schema-qualified to avoid
-- reliance on session-level search_path state under Supavisor transaction pooling.

-- 1. Extend public.reports with reportability and human-review fields.
ALTER TABLE public.reports
    DROP CONSTRAINT IF EXISTS reports_status_check;

ALTER TABLE public.reports
    ADD CONSTRAINT reports_status_check CHECK (
        status IN (
            'upload_pending',
            'uploaded',
            'analysis_pending',
            'awaiting_user_review',
            'not_reportable',
            'pending_human_review',
            'submitted',
            'verified',
            'rejected',
            'cleanup_in_progress',
            'resolved',
            'processing_failed',
            'rejected_by_validation'
        )
    );

ALTER TABLE public.reports
    ADD COLUMN IF NOT EXISTS reportability text CHECK (
        reportability IS NULL
        OR reportability IN ('reportable', 'not_reportable', 'uncertain')
    ),
    ADD COLUMN IF NOT EXISTS hazard_certainty text CHECK (
        hazard_certainty IS NULL
        OR hazard_certainty IN (
            'standard_observable',
            'visually_suspected_hazardous',
            'ambiguous_requires_human_review'
        )
    ),
    ADD COLUMN IF NOT EXISTS ai_confidence text CHECK (
        ai_confidence IS NULL
        OR ai_confidence IN ('low', 'medium', 'high')
    ),
    ADD COLUMN IF NOT EXISTS environmental_severity text CHECK (
        environmental_severity IS NULL
        OR environmental_severity IN (
            'insignificant',
            'low',
            'moderate',
            'high',
            'unknown'
        )
    ),
    ADD COLUMN IF NOT EXISTS requires_human_review boolean NOT NULL DEFAULT false;

-- 2. Extend public.incident_clusters with remediation lifecycle fields.
ALTER TABLE public.incident_clusters
    DROP CONSTRAINT IF EXISTS incident_clusters_status_check;

ALTER TABLE public.incident_clusters
    ADD CONSTRAINT incident_clusters_status_check CHECK (
        status IN (
            'candidate',
            'active',
            'stale',
            'ngo_approved',
            'cleanup_in_progress',
            'resolved',
            'reassessment_needed'
        )
    );

ALTER TABLE public.incident_clusters
    ADD COLUMN IF NOT EXISTS remediation_status text NOT NULL DEFAULT 'open' CHECK (
        remediation_status IN (
            'open',
            'verified',
            'cleanup_proposed',
            'funded',
            'in_progress',
            'completed_pending_reassessment',
            'resolved'
        )
    ),
    ADD COLUMN IF NOT EXISTS requires_reassessment boolean NOT NULL DEFAULT false;

-- 3. Role assignments (default-deny client writes; managed by backend/admin).
CREATE TABLE IF NOT EXISTS public.user_roles (
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    role text NOT NULL CHECK (role IN ('citizen', 'ngo_staff', 'reviewer', 'admin')),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (user_id, role)
);

-- 4. Approved NGO partner registry.
CREATE TABLE IF NOT EXISTS public.ngo_partners (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    name text NOT NULL,
    registration_ref text NOT NULL,
    contact_email text,
    verification_status text NOT NULL DEFAULT 'pending' CHECK (
        verification_status IN ('pending', 'approved', 'suspended')
    ),
    approved_by uuid REFERENCES public.profiles (user_id),
    approved_at timestamptz,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- 5. NGO coordinator and supervisor memberships.
CREATE TABLE IF NOT EXISTS public.ngo_members (
    ngo_id uuid NOT NULL REFERENCES public.ngo_partners (id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    member_role text NOT NULL CHECK (member_role IN ('coordinator', 'supervisor')),
    created_at timestamptz NOT NULL DEFAULT now(),
    PRIMARY KEY (ngo_id, user_id)
);

-- 6. Human/NGO verification audit trail for reports.
CREATE TABLE IF NOT EXISTS public.report_verifications (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    report_id uuid NOT NULL REFERENCES public.reports (id) ON DELETE CASCADE,
    reviewer_user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    ngo_id uuid REFERENCES public.ngo_partners (id) ON DELETE SET NULL,
    decision text NOT NULL CHECK (decision IN ('verified', 'rejected', 'needs_more_info')),
    inspection_notes text,
    created_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS idx_report_verifications_report_created
    ON public.report_verifications (report_id, created_at DESC);

-- 7. NGO cleanup projects with independent funding authorization and cluster uniqueness.
CREATE TABLE IF NOT EXISTS public.cleanup_projects (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    cluster_id uuid NOT NULL REFERENCES public.incident_clusters (id) ON DELETE RESTRICT,
    ngo_id uuid NOT NULL REFERENCES public.ngo_partners (id) ON DELETE RESTRICT,
    created_by uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    title text NOT NULL,
    location_public extensions.geography(Point, 4326) NOT NULL,
    scheduled_start timestamptz NOT NULL,
    scheduled_end timestamptz NOT NULL,
    safety_requirements text NOT NULL,
    participant_roles_json jsonb NOT NULL DEFAULT '[]'::jsonb,
    budget_inr numeric(12, 2) NOT NULL CHECK (budget_inr >= 0),
    funding_status text NOT NULL DEFAULT 'proposed' CHECK (
        funding_status IN ('proposed', 'approved', 'funded', 'rejected', 'closed')
    ),
    approved_by uuid REFERENCES public.profiles (user_id),
    approved_at timestamptz,
    project_status text NOT NULL DEFAULT 'draft' CHECK (
        project_status IN (
            'draft',
            'open_for_registration',
            'in_progress',
            'completed',
            'cancelled'
        )
    ),
    overlap_review_required boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK (scheduled_end > scheduled_start)
);

CREATE UNIQUE INDEX IF NOT EXISTS uq_cleanup_projects_active_cluster
    ON public.cleanup_projects (cluster_id)
    WHERE project_status IN ('draft', 'open_for_registration', 'in_progress')
      AND funding_status <> 'rejected';

DROP TRIGGER IF EXISTS trg_cleanup_projects_set_updated_at ON public.cleanup_projects;
CREATE TRIGGER trg_cleanup_projects_set_updated_at
    BEFORE UPDATE ON public.cleanup_projects
    FOR EACH ROW
    EXECUTE FUNCTION public.set_updated_at();

CREATE OR REPLACE FUNCTION public.enforce_cleanup_funding_authorization()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    IF NEW.funding_status IN ('approved', 'funded')
       AND NEW.funding_status IS DISTINCT FROM OLD.funding_status THEN
        IF NEW.approved_by IS NULL OR NOT (NEW.approved_by IS DISTINCT FROM NEW.created_by) THEN
            RAISE EXCEPTION 'Cleanup funding approval requires an independent approved_by user distinct from created_by';
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM public.user_roles ur
            WHERE ur.user_id = NEW.approved_by
              AND ur.role IN ('reviewer', 'admin')
        ) THEN
            RAISE EXCEPTION 'Cleanup funding approver must hold reviewer or admin role';
        END IF;

        IF EXISTS (
            SELECT 1
            FROM public.ngo_members nm
            WHERE nm.ngo_id = NEW.ngo_id
              AND nm.user_id = NEW.approved_by
        ) THEN
            RAISE EXCEPTION 'NGO members cannot approve funding for their own NGO cleanup project';
        END IF;

        IF NOT EXISTS (
            SELECT 1
            FROM public.ngo_partners np
            WHERE np.id = NEW.ngo_id
              AND np.verification_status = 'approved'
        ) THEN
            RAISE EXCEPTION 'Cleanup funding requires an approved NGO partner';
        END IF;
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cleanup_projects_funding_auth ON public.cleanup_projects;
CREATE TRIGGER trg_cleanup_projects_funding_auth
    BEFORE UPDATE ON public.cleanup_projects
    FOR EACH ROW
    EXECUTE FUNCTION public.enforce_cleanup_funding_authorization();

-- 8. Cleanup participant applications (excludes original reporters from paid roles).
CREATE TABLE IF NOT EXISTS public.cleanup_applications (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    project_id uuid NOT NULL REFERENCES public.cleanup_projects (id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    role_name text NOT NULL,
    participation_type text NOT NULL CHECK (
        participation_type IN ('paid', 'volunteer_unpaid')
    ),
    status text NOT NULL DEFAULT 'applied' CHECK (
        status IN ('applied', 'selected', 'rejected', 'withdrawn')
    ),
    is_original_reporter boolean NOT NULL DEFAULT false,
    created_at timestamptz NOT NULL DEFAULT now(),
    UNIQUE (project_id, user_id)
);

CREATE OR REPLACE FUNCTION public.enforce_original_reporter_cleanup_rule()
RETURNS trigger
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
    NEW.is_original_reporter := EXISTS (
        SELECT 1
        FROM public.cleanup_projects cp
        JOIN public.cluster_reports cr ON cr.cluster_id = cp.cluster_id
        JOIN public.reports r ON r.id = cr.report_id
        WHERE cp.id = NEW.project_id
          AND r.user_id = NEW.user_id
    );

    IF NEW.is_original_reporter AND NEW.participation_type = 'paid' THEN
        RAISE EXCEPTION 'Original reporters cannot apply for paid cleanup roles on their own reported incident';
    END IF;

    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_cleanup_applications_original_reporter ON public.cleanup_applications;
CREATE TRIGGER trg_cleanup_applications_original_reporter
    BEFORE INSERT OR UPDATE ON public.cleanup_applications
    FOR EACH ROW
    EXECUTE FUNCTION public.enforce_original_reporter_cleanup_rule();

-- 9. Supervisor-verified attendance and off-app compensation tracking.
CREATE TABLE IF NOT EXISTS public.cleanup_attendance_records (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    application_id uuid NOT NULL UNIQUE REFERENCES public.cleanup_applications (id) ON DELETE CASCADE,
    project_id uuid NOT NULL REFERENCES public.cleanup_projects (id) ON DELETE CASCADE,
    user_id uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE CASCADE,
    checked_in_at timestamptz,
    checked_out_at timestamptz,
    verified_hours numeric(5, 2) NOT NULL DEFAULT 0 CHECK (verified_hours >= 0),
    training_completed boolean NOT NULL DEFAULT false,
    certificate_issued boolean NOT NULL DEFAULT false,
    verified_by_supervisor_id uuid REFERENCES public.profiles (user_id),
    compensation_status text NOT NULL DEFAULT 'not_applicable' CHECK (
        compensation_status IN ('not_applicable', 'pending_payout', 'paid_verified')
    ),
    payout_amount_inr numeric(10, 2) NOT NULL DEFAULT 0 CHECK (payout_amount_inr >= 0),
    payout_reference text,
    created_at timestamptz NOT NULL DEFAULT now()
);

-- 10. Cleanup completion records and post-cleanup reassessment state.
CREATE TABLE IF NOT EXISTS public.cleanup_completion_records (
    id uuid PRIMARY KEY DEFAULT extensions.gen_random_uuid(),
    project_id uuid NOT NULL UNIQUE REFERENCES public.cleanup_projects (id) ON DELETE CASCADE,
    cluster_id uuid NOT NULL REFERENCES public.incident_clusters (id) ON DELETE RESTRICT,
    completion_notes text NOT NULL,
    waste_handover_summary text NOT NULL,
    after_media_storage_path text,
    reassessment_status text NOT NULL DEFAULT 'pending_fresh_evidence' CHECK (
        reassessment_status IN ('pending_fresh_evidence', 'reassessed')
    ),
    verified_by uuid NOT NULL REFERENCES public.profiles (user_id) ON DELETE RESTRICT,
    completed_at timestamptz NOT NULL DEFAULT now()
);

-- Default-deny RLS on all new tables (no policies for anon or authenticated;
-- backend-only access via server-side credentials).
ALTER TABLE public.user_roles ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ngo_partners ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ngo_members ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.report_verifications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cleanup_projects ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cleanup_applications ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cleanup_attendance_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.cleanup_completion_records ENABLE ROW LEVEL SECURITY;
