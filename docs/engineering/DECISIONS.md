# Decisions

## D-001 — Antigravity is the project development environment
Status: Accepted by the user in the supplied architecture correction.
Rationale: Codex builds this repository's Antigravity infrastructure; Antigravity will later run the EnviroWatch development agents.

## D-002 — Product architecture remains pending
Status: Not decided.
Rationale: Architecture, data model, API contracts, and AI workflow documents are scheduled for drafting after TASK-001 passes verification.

## D-003 — Use current global Stitch MCP registration
Status: Verified operational in Antigravity session (2026-12-06).
Evidence: `stitch` MCP `get_project`, `list_screens`, `get_screen`, and `download_file` succeeded for project `2444970936281180847` and screen `377d18a0eec640c899dd2f4ec1b2775f`.

## D-004 — SRS is the baseline, not the only source of truth
Status: Approved by the user.
Decision: Use the SRS as the initial product requirements baseline together with current user-approved directions, approved Stitch/product designs, and accepted architecture/contracts. Verified technical sources inform feasibility. Preserve traceability and ask before material conflict resolution.

## D-005 — Pre-implementation stress review and mitigation approval
Status: Approved by the user.
Decision: Before each implementation task, review likely flaws and task-relevant failure modes. Present evidence and the smallest mitigation with trade-offs for user approval. If declined, record the accepted risk and continue original scope unless it violates an approved requirement or presents critical security, data-loss, or safety risk.

## D-006 — India-wide coverage (supersedes SRS ASM-001)
Status: Approved by the user (2026-12-06).
Decision: EnviroWatch is intended for use throughout India, not just Pune. Remove the Pune pilot assumption (`ASM-001` in `docs/srs.pdf`, p. 4) from all future architecture, configuration, and documentation. Support locations across India from the beginning.

## D-007 — No hardcoded application data
Status: Approved by the user (2026-12-06).
Decision:
- No hardcoded Pune coordinates or location boundaries.
- No hardcoded incident markers, report counts, or hotspot information.
- No fabricated production reports or environmental risk assessments.
- All geographical information and environmental reports must be retrieved dynamically from the database.
- Risk zones must be calculated from actual submitted reports.
- Clustering thresholds must be centrally configurable rather than scattered hardcoded constants.
- Areas without sufficient reports must be identified as having insufficient data (`insufficient_evidence`), not classified as low risk.
- Synthetic data is permitted only in isolated tests or explicitly labelled development demonstrations.

## D-008 — Exclude Rewards & Community Contribution from hackathon MVP
Status: Approved by the user (2026-12-06).
Decision: Exclude Stitch screen `24439f8004c64970aa68cc17ee17c497` (*Rewards & Community Contribution*) from the hackathon MVP, consistent with `docs/srs.pdf` (pp. 1, 21). Do not implement rewards, cryptocurrency, cash payouts, or a rewards system. Do not delete the existing Stitch screen; mark it outside current implementation scope.

## D-009 — Preserve approved Stitch design baseline
Status: Approved by the user (2026-12-06).
Decision: Retrieve `AI Analysis Results & Submit` (`377d18a0eec640c899dd2f4ec1b2775f`) and its associated assets without modifying the original Stitch project or redesigning the approved screen.

## D-010 — Post-task pre-push security review and push prompt
Status: Approved by the user (2026-12-06).
Decision: After each completed task passes QA, run `pre-push-security-review` (`security-reviewer` at MEDIUM) and ask the user whether to commit and push to GitHub. Never commit or push without explicit user approval.

## D-011 — Specialist delegation via `invoke_subagent`
Status: Approved by the user (2026-12-06).
Decision: Delegate implementation tasks to specialist agents (`database-engineer`, `fastapi-backend`, `ai-workflow`, `flutter-frontend`) via native `invoke_subagent` (since `scripts/antigravity-dispatch.ps1` `agy --print` lacks file-write/command tools). Keep `risk-reviewer`, `qa-verifier`, and `security-reviewer` delegated via `invoke_subagent` as well.

## D-012 — User executes Git commit/push commands
Status: Approved by the user (2026-12-06).
Decision: The agent runs `pre-push-security-review` and prepares exact Git commands for the user to paste and run; the agent does not run `git commit` or `git push`.

## D-013 — Defer Google OAuth; Email/Password Auth for MVP
Status: Approved by the user (2026-12-06).
Decision: Remove Google OAuth from the hackathon MVP (`TASK-006`). Implement Supabase email/password registration, login, persistent sessions, profile creation/editing, unique username validation, and sign-out, while keeping `AuthRepository` / `AuthController` extensible for future OAuth.

## D-014 — Core Product Revision: AI Reportability Screening, NGO-Led Cleanups & Auditable Funding (No Reporting Rewards)
Status: Approved by the user (2026-12-06).
Decision: Reconcile EnviroWatch around the end-to-end civic action loop (`REPORT -> AI SCREENING -> VERIFICATION -> RISK MAPPING -> NGO APPROVAL -> COMMUNITY CLEANUP -> VERIFIED COMPENSATION -> RESOLUTION TRACKING`):
1. **AI Reportability Screening:** Screen uploads into `reportable`, `not_reportable`, or `uncertain` (with `visually_suspected_hazardous` instead of `confirmed_toxic`, and separate `ai_confidence` vs `environmental_severity`). Exclude `not_reportable` from clusters, risk zones, hotspots, and cleanup funding; route `uncertain` potentially hazardous items to human review.
2. **Zero Rewards for Reporting:** Keep zero cash, points, or per-photo/per-kg/per-bag payouts for submitting reports.
3. **NGO-Managed Community Cleanups & Auditable Funding:** Approved NGOs independently inspect verified incidents, propose scoped cleanup projects with role/shift compensation and budgets, receive independent EnviroWatch funding approval (off-app payout execution for MVP, auditable in DB), manage participant registration/attendance/waste handover, and track resolution via fresh-evidence reassessment. Exclude the original reporter from **paid** participation on the specific incident they reported.

## D-015 — Profile Dashboard, Non-Monetary Badging, Participation Reliability & Account Deletion
Status: Approved by the user (2026-12-06).
Decision:
1. **Profile & Avatar Isolation:** Upgrade Profile into a dashboard (avatar upload/crop/remove, My Reports, NGO Participation History, Badges, Certificates/Training, Account Deletion). Gallery selection is permitted **exclusively** for profile avatars stored under `avatars/{user_id}/`; environmental reporting remains strictly camera-only.
2. **Backend-Controlled Non-Monetary Badges:** Award recognition-only badges for unique verified reportable incidents (1, 5, 10, 25, 50, 100), NGO-verified completed cleanups (1, 5, 10, 25), and verified NGO training completion. Never count duplicates, `not_reportable`, rejected, or unverified reports, or incomplete applications.
3. **No-Show Allegations, Appeals & Progressive Restrictions:** NGO no-show allegations never auto-restrict; only independent reviewer confirmation counts toward rolling 12-month progressive temporary restrictions (30 / 60 / 90 days + manual review; no permanent auto-ban). Enforce active restrictions server-side (before Groq inference) on reporting and cleanup applications while preserving read-only map/alerts/browsing and appeals.
4. **Auditable Account Deletion:** Reauthenticate, remove avatar & personal notifications, cancel upcoming applications, anonymize profile tombstones (`profiles.user_id` retained without `auth.users` FK cascade), delete Supabase Auth user via server-side admin API, and preserve environmental/financial audit integrity.
