# EnviroWatch SRS Analysis

**Status:** Complete first-pass analysis of the user's draft baseline.  
**Source reviewed:** docs/srs.pdf (23 pages; document version 1.0, dated 6 December 2026).  
**Source integrity:** The supplied PDF was read and visually reviewed. It was not modified, renamed, or replaced. Its double extension is preserved. This analysis is a separate engineering document.

## Source-of-truth policy

This SRS is the initial requirements baseline, not the sole source of truth. Current explicit user decisions, approved Stitch/product designs, accepted architecture/contracts, and verified technical constraints supplement it by domain. The user can approve changes to product intent. Preserve requirement IDs/page references and record approved clarifications in separate project records. If sources are unclear or conflict, ask; do not silently choose or invent.

The SRS itself labels version 1.0 a draft baseline for implementation planning. It says technical choices are recommended/provisional and do not prove services, credentials, or deployments are configured. Nothing in this analysis changes that source.

## Product scope and roles

The MVP has exactly four primary capabilities (p.1): photo-based environmental reporting; an interactive geographical risk map; geographical incident clustering/hotspot detection; and compound environmental health-risk assessment/community alerts. Authentication, profiles, image storage, caching, privacy, settings, and testing are supporting capabilities.

Users are registered citizens, authenticated reporters, nearby users who opt into alerts, and a technical system operator. There is no public-facing municipal/government role.

Explicit exclusions (pp.1-2, 21-22): municipal complaint workflows/integrations, blockchain or rewards, independent sensor networks, satellite monitoring, population-density/live crowd analysis, diagnosis/disease/outbreak claims from photos, public social/chat/marketplace, an unapproved admin portal, voice, and weather. Future enhancements remain deferred unless separately approved.

## Proposed architecture stated by the SRS

These are the document's baseline choices, still subject to current official documentation, installed toolchain, and user approval before implementation:

- Android-first Flutter client; presentation separated from data and business rules; offline drafts and cached reads.
- Python/FastAPI modular-monolith backend; no microservices without measured need.
- Supabase Auth and Storage with PostgreSQL/PostGIS; version-controlled migrations and spatial indexes.
- LangGraph orchestrates a deterministic, stateful AI workflow; server-side Groq vision integration; Pydantic validation.
- Geographic filtering/clustering and risk-priority rules are deterministic/configurable. LLMs may describe validated evidence; they must not choose an unconstrained risk score or publish alerts.
- SQLite is the preferred initial local store; package candidates in the SRS are not approval to install them.
- Map/tile provider, exact model, push provider, OAuth redirect details, and live service credentials remain to be verified/selected.

## Functional requirement traceability

The implementation/component and acceptance references below are proposals derived from the baseline, not approvals to begin implementation. AC labels are analysis references to the SRS acceptance criteria/workflows, not new SRS requirement IDs.

| Requirement ID | Page | Requirement intent | Proposed component / approach | Acceptance evidence | Dependencies |
|---|---:|---|---|---|---|
| FR-AUTH-001 | 4 | Register with email/password | Flutter + Supabase Auth | AC-AUTH | D-AUTH |
| FR-AUTH-002 | 4 | Google OAuth through Supabase Auth | Flutter redirect flow + Supabase Auth | AC-AUTH; configured return to app | D-AUTH, OAuth setup |
| FR-AUTH-003 | 4 | Sign in and sign out | Flutter auth state + Supabase Auth | AC-AUTH | D-AUTH |
| FR-AUTH-004 | 4 | Password recovery | Supabase Auth flow + app deep link | AC-AUTH | D-AUTH |
| FR-AUTH-005 | 4 | Profile linked to Auth user ID | Profile persistence keyed by verified user ID | AC-AUTH; ownership checks | D-AUTH |
| FR-AUTH-006 | 4 | Unique, validated username | Backend validation + database uniqueness | Duplicate rejected clearly | D-AUTH |
| FR-AUTH-007 | 4 | Keep email out of public report/map responses | Public-safe response schemas | AC-AUTH; public payload inspection | D-AUTH, D-PRIVACY |
| FR-AUTH-008 | 4 | FastAPI verifies bearer token and derives identity from claims | Backend auth middleware/dependency | Invalid/missing/expired token rejected | D-AUTH |
| FR-AUTH-009 | 4 | Backend enforces authorization independently of UI | Server-side ownership/role checks | User A cannot access User B data | D-AUTH, D-SECURITY |
| FR-AUTH-010 | 4 | Account deletion subject to retention rules (P1) | Auth/profile deletion workflow after policy decision | Deletion and retention behavior verified | D-AUTH, retention decision |
| FR-REPORT-001 | 5 | Capture an image with device camera | Flutter camera/report flow | AC-REPORT | D-REPORT |
| FR-REPORT-002 | 5 | Select an image from gallery | Flutter picker/report flow | AC-REPORT | D-REPORT |
| FR-REPORT-003 | 5 | Validate file type, decodability, configured size | Client precheck + authoritative backend validation | Invalid/corrupt/oversized files rejected before AI | D-REPORT |
| FR-REPORT-004 | 5 | Request location permission only when needed and explain why | Contextual permission flow | Permission timing and denial behavior tested | D-REPORT, D-PRIVACY |
| FR-REPORT-005 | 5 | Allow approximate manual location if GPS unavailable, subject to policy | Manual location UX + backend validation | User can proceed only under approved policy | D-REPORT, location policy |
| FR-REPORT-006 | 5 | Securely receive/store image or authorized reference | FastAPI + private Supabase Storage | Unauthorized access denied | D-REPORT, D-SECURITY |
| FR-REPORT-007 | 5 | Sanitize image metadata where appropriate | Image handling before external AI/public use | Metadata policy verified; EXIF GPS not exposed | D-REPORT, D-PRIVACY |
| FR-REPORT-008 | 5 | Identify visible observations from image | Server-side AI workflow | AC-AI; observation is grounded in image | D-AI |
| FR-REPORT-009 | 5 | Support six listed hazard categories including other/uncertain | Versioned category enum shared by API/AI/UI | Supported category and uncertainty cases tested | D-REPORT, D-AI |
| FR-REPORT-010 | 5 | Return structured classification, description, evidence, uncertainty | Versioned Pydantic response contract | Schema and semantic validation pass | D-AI, API contract |
| FR-REPORT-011 | 5 | User reviews/corrects category and description | Flutter review/submit flow | Wrong suggestion can be corrected before submit | D-REPORT, D-AI |
| FR-REPORT-012 | 5 | Persist user-confirmed report with owner/time/media/category/location | FastAPI service + PostgreSQL/storage | Persisted record matches reviewed submission | D-REPORT, D-AUTH, D-GEO |
| FR-REPORT-013 | 5 | Unique report ID and explicit processing/submission state | Backend-owned state machine | State transitions documented; no false submitted state | D-REPORT |
| FR-REPORT-014 | 5 | Idempotent retries prevent duplicate report creation | Idempotency key + unique constraint/transaction | Same logical retry creates one record | D-REPORT |
| FR-REPORT-015 | 5 | Identify likely duplicates for review without auto-deleting (P1) | Duplicate-candidate signal/review | Valid observations are not auto-deleted | D-REPORT, D-GEO |
| FR-AI-001 | 6 | Server invokes vision-capable model | Backend provider adapter | Live capability verified against current provider docs | D-AI, Groq credential/model |
| FR-AI-002 | 6 | Describe visible evidence and distinguish observation/inference | Constrained prompt + output validation | Grounded observation and caveats in output | D-AI |
| FR-AI-003 | 6 | Versioned Pydantic output schema | Backend schema module/version field | Valid/invalid schema cases tested | D-AI, API contract |
| FR-AI-004 | 6 | Validate model output before storage/return | Backend validation boundary | Malformed response rejected/recovered | D-AI |
| FR-AI-005 | 6 | Include category, observations, explanation, uncertainty/limits | Explicit response model | Required fields and limits verified | D-AI |
| FR-AI-006 | 6 | Support uncertain/not-enough-evidence outcome | Explicit enum/state | Ambiguous/poor images return uncertainty | D-AI, evaluation set |
| FR-AI-007 | 6 | No confirmed disease/pathogen/outbreak from image | Prompt, schema semantics, UI copy review | No diagnostic claims in results/alerts | D-AI, D-ALERT |
| FR-AI-008 | 6 | Recover from timeout, rate limit, provider or malformed-output failure | Timeouts, bounded retry/error states | Recoverable errors; no report corruption | D-AI |
| FR-AI-009 | 6 | Reuse classification only for matching hash/model/prompt/schema (P1) | Versioned cache key | Cache hit only when all versions/hash match | D-AI |
| FR-AI-010 | 6 | Cached classification is not current hotspot/risk assessment | Separate cache/state domains | Assessment re-evaluates current reports/rules | D-AI, D-RISK |
| FR-MAP-001 | 6 | Interactive map is primary way to explore reports/hotspots | Flutter map + map API | AC-MAP | D-MAP, D-GEO |
| FR-MAP-002 | 6 | Show authorized public-safe individual reports | Public-safe map feature response | Public payload excludes restricted fields | D-MAP, D-PRIVACY |
| FR-MAP-003 | 6 | Distinguish clusters/hotspots from report markers | Separate feature type/symbols | Individual and aggregate items distinguishable | D-MAP, D-GEO |
| FR-MAP-004 | 6 | Visually distinguish Low/Moderate/High/Insufficient Evidence | Tokens + labels/icons, not color alone | All four states distinct in both themes | D-MAP, D-DESIGN |
| FR-MAP-005 | 6 | Zoom, pan, select marker/region | Flutter map interactions | Map interaction tests pass | D-MAP |
| FR-MAP-006 | 7 | Filter hazard, priority, reporting period | Shared filter state + bounded API params | Filters consistently affect displayed features | D-MAP, API contract |
| FR-MAP-007 | 7 | Report selection shows image/category/approx location/time/status/assessment | Authorized detail view | No exact coordinate or reporter identity shown | D-MAP, D-PRIVACY |
| FR-MAP-008 | 7 | Hotspot selection shows extent/count/categories/window/priority/evidence | Hotspot detail API/view | Contributing source reports traceable | D-MAP, D-GEO, D-RISK |
| FR-MAP-009 | 7 | Label zones as inferred, not verified contamination boundary | UI copy and map legend | Labels/copy clearly indicate inferred area | D-MAP, D-DESIGN |
| FR-MAP-010 | 7 | Public API hides exact coordinates and reporter identity | Public DTO + coordinate generalization | Payload/security tests show no private fields | D-MAP, D-PRIVACY |
| FR-MAP-011 | 7 | Show update time and stale/offline state (P1) | Cache metadata + UI state | Stale data labeled with timestamp | D-MAP, D-OFFLINE |
| FR-MAP-012 | 7 | Current-location view when permission granted (P1) | Location permission + map camera | Works when allowed; graceful denial | D-MAP, D-PRIVACY |
| FR-CLUSTER-001 | 7 | Find candidate reports in configurable radius/time window | PostGIS indexed proximity query | Boundary tests for distance/time | D-GEO |
| FR-CLUSTER-002 | 7 | Defaults 100 metres/48 hours unless owner changes | Config values, not hard-coded city logic | Defaults configurable and documented | D-GEO, owner confirmation |
| FR-CLUSTER-003 | 7 | Hotspot threshold at least 3 reports/2 users, configurable | Deterministic eligibility rules | Threshold and distinct-user tests | D-GEO, calibration |
| FR-CLUSTER-004 | 7 | Keep non-qualifying reports individually visible | Separate report feature from hotspot eligibility | Lone reports remain accessible | D-GEO, D-MAP |
| FR-CLUSTER-005 | 7 | Retries not counted as distinct reports | Shared idempotent identity | Duplicate retry excluded from count | D-GEO, D-REPORT |
| FR-CLUSTER-006 | 7 | Consider category, time, distance, independent reporters | Explainable deterministic relatedness rules | Category/time/distance boundaries tested | D-GEO |
| FR-CLUSTER-007 | 7 | Trace each assessment to contributing reports | Join/association with source IDs | Assessment lists source reports | D-GEO, D-RISK |
| FR-CLUSTER-008 | 8 | Recalculate affected clusters on report/status changes | Service/event-driven recalculation within modular monolith | State-change integration cases pass | D-GEO, D-REPORT |
| FR-CLUSTER-009 | 8 | Do not equate all nearby reports to same hazard | Category/relatedness checks | Unrelated nearby cases stay separate | D-GEO |
| FR-CLUSTER-010 | 8 | Support expiration/reassessment for stale observations (P1) | Configurable freshness/reassessment | Stale cluster state tested | D-GEO, stale-data policy |
| FR-RISK-001 | 8 | Assess hotspot from contributing observations/evidence | Assessment service consumes traceable reports | Assessment inputs are inspectable | D-RISK, D-GEO |
| FR-RISK-002 | 8 | Identify plausible concerns and exposure pathways | Grounded explanation from validated observations | No unsupported pathway assertions | D-RISK |
| FR-RISK-003 | 8 | Distinguish observations from implications | Separate fields/wording | UI/API labels fact vs possible implication | D-RISK |
| FR-RISK-004 | 8 | Deterministic documented priority, not unconstrained LLM score | Versioned configurable rules | Rule tests reproduce priority | D-RISK, calibration |
| FR-RISK-005 | 8 | Include rationale, sources, uncertainty, limitations | Assessment response/data model | Evidence/limitations visible and traceable | D-RISK |
| FR-RISK-006 | 8 | Separate severity/confidence/exposure only with supporting data; no population analysis | Separate supported fields; omit unsupported population dimension | Unsupported dimension absent | D-RISK, data availability |
| FR-RISK-007 | 8 | No confirmed disease/pathogen/outbreak from photos | Policy enforced in prompt/rules/copy | Assessment and alerts contain no confirmation claims | D-RISK, D-AI |
| FR-RISK-008 | 8 | Support insufficient-evidence outcome | Explicit state in rule and API | Sparse/contradictory evidence yields this outcome | D-RISK |
| FR-RISK-009 | 8 | Version assessment for rule/evidence traceability | Store rule version and source IDs | Historical result identifies version/evidence | D-RISK |
| FR-RISK-010 | 8 | Reassess when new evidence materially changes cluster (P1) | Reassessment trigger | Added evidence updates version and trace | D-RISK, D-GEO |
| FR-ALERT-001 | 9 | Alert candidate only when configured priority/evidence met | Backend rule gate | Below-threshold cases produce no candidate | D-ALERT, D-RISK |
| FR-ALERT-002 | 9 | Target only opted-in users satisfying proximity rule | Preferences + approximate/private spatial query | Non-opted-in/out-of-area users excluded | D-ALERT, D-PRIVACY |
| FR-ALERT-003 | 9 | State hazards, approximate area, priority reason, limits | Cautious alert template | Required evidence and limitation present | D-ALERT, D-RISK |
| FR-ALERT-004 | 9 | Use cautious language; no confirmed outbreak implication | Reviewed strings/content | Alert copy has no diagnosis/outbreak claim | D-ALERT |
| FR-ALERT-005 | 9 | Provide in-app inbox | Backend notification records + Flutter view | User can list/open alert | D-ALERT |
| FR-ALERT-006 | 9 | Push may be enabled after provider/credentials (P1) | Deferred adapter pending provider choice | Only enabled after provider configured | D-ALERT, push credentials |
| FR-ALERT-007 | 9 | Suppress repeated alerts for unchanged assessment | Version-aware suppression window | Repeated unchanged state suppressed | D-ALERT |
| FR-ALERT-008 | 9 | Users manage alert preferences | Preference API + settings UI | Preference changes affect delivery | D-ALERT |

## Non-functional requirement traceability

| Requirement ID | Page | Intent | Proposed implementation | Acceptance evidence / dependencies |
|---|---:|---|---|---|
| NNFR-PERF-001 | 10 | Target first useful cached content within 2s on representative Android device | Flutter cache/local persistence; benchmark | Measure on agreed device; target is proposed, not measured |
| NNFR-PERF-002 | 10 | Target non-AI API p95 under 1s at agreed pilot load | Bounded/paginated APIs, indexes; load profile | Benchmark at agreed pilot load |
| NNFR-PERF-003 | 10 | Measure AI latency separately and show processing state | Instrumented async processing states | AI timing reported independently |
| NNFR-PERF-004 | 10 | Index and benchmark spatial queries | PostGIS GiST index and representative dataset | Query plan/benchmark evidence |
| NNFR-REL-001 | 10 | Network failure must not discard local draft | Durable local draft state machine | Offline/restart/retry test |
| NNFR-REL-002 | 10 | Submission retries are idempotent | Idempotency key and transactional persistence | Repeated submission yields one record |
| NNFR-REL-003 | 10 | AI outage cannot corrupt persisted report | Separate report persistence and AI process state | Provider failure preserves report |
| NNFR-OFFLINE-001 | 10 | Create/retain drafts offline | App-private local store | Create/restart/read draft offline |
| NNFR-OFFLINE-002 | 10 | Read cached report/hotspot data offline with stale indication | Cache freshness metadata + UI | Offline/stale status visible |
| NNFR-OFFLINE-003 | 10 | Retry uploads only under allowed platform opportunity | Bounded sync/retry logic | Retry behavior tested; no guaranteed background claim |
| NNFR-SEC-001 | 10 | All network traffic uses TLS | HTTPS/TLS provider configuration | Endpoint/config inspection |
| NNFR-SEC-002 | 10 | Privileged keys server-side | Environment/secret management; no keys in Flutter | Bundle and repository scan |
| NNFR-SEC-003 | 10 | Protected routes verify auth and authorization | FastAPI JWT validation + ownership checks | Invalid token and cross-user tests |
| NNFR-PRIV-001 | 10 | No exact coordinates in public map/report payloads | Separate exact/private vs approximate/public fields | API privacy tests |
| NNFR-PRIV-002 | 10 | No reporter identity/email in public report views | Public-safe response schema | Response inspection |
| NNFR-MAINT-001 | 11 | Modules have clear responsibilities/interfaces | Modular monolith with explicit contracts | Contract/module review |
| NNFR-MAINT-002 | 11 | Schema changes tracked through migrations | Version-controlled SQL migrations | Fresh migration/test database run |
| NNFR-TEST-001 | 11 | Core rules, repos, routes, AI validation automated-tested | Flutter Test/Pytest or verified existing tooling | Required tests run and reported |
| NNFR-ACCESS-001 | 11 | Risk not conveyed by color alone | Labels/icons/semantics in both themes | Accessibility/widget review |

## Acceptance groups and proposed task dependencies

- **AC-AUTH (pp.4-5):** registration/sign-in/out/recovery; OAuth returns to app; duplicate username rejected; invalid/expired token denied; public responses exclude email/private identity.
- **AC-REPORT (pp.5-6):** invalid/corrupt image rejected before AI; user can correct classification; network failure is not false success; retries do not duplicate; observed and server receipt times remain separate.
- **AC-AI (p.6, pp.18-19):** versioned valid output, uncertainty cases, malformed/provider failures recovered; reviewed image evaluation set includes each class, multiple hazards, poor lighting/blur/occlusion/ambiguous/non-hazard/uncertain cases. Metrics/thresholds are not specified and must not be invented.
- **AC-MAP (pp.7, 18-19):** filters consistent, source reports traceable, exact GPS/identity absent publicly, insufficient evidence distinct from low, stale cached data labeled.
- **AC-GEO (pp.7-8, 18):** configurable radius/window/threshold, distinct-user count, duplicate exclusion, category relatedness, boundary and source-traceability tests.
- **AC-RISK (pp.8-9, 18):** evidence-grounded rationale and limitations; deterministic reproducible priority; uncertainty and insufficient evidence; no diagnosis/outbreak claims.
- **AC-ALERT (pp.9-10, 18):** opted-in eligible recipients only; clear evidence/area/limitations; unchanged assessment suppression; preference filtering.
- **AC-SECURITY (pp.16-19):** invalid JWT, cross-user access denial, approximate-only public coordinates, storage/RLS access, rate limits, secret absence, malformed image rejection.
- **AC-OFFLINE (pp.10, 15-16, 18):** durable local draft, server acknowledgement as submission boundary, safe retry/idempotency, cached stale state.
- **AC-DESIGN (p.18):** light/dark consistency; risk state includes text/icon and does not rely only on color.

Dependency groups referenced by the matrix:
- **D-AUTH:** Supabase Auth project configuration, Google OAuth client/redirect setup, profile store, JWT verification, authorization rules.
- **D-REPORT:** camera/gallery, upload/storage policy, image validation/metadata rules, location policy, report state model, AI analysis API.
- **D-AI:** server-side Groq credential when live inference is approved; current vision model and schema capability verification; prompt/schema versions and evaluation data.
- **D-MAP:** selected tile provider/terms, public-safe map API, map filters, location permission.
- **D-GEO:** Supabase PostgreSQL/PostGIS availability, configurable radius/window/threshold, coordinate generalization and privacy method.
- **D-RISK:** validated cluster evidence, approved deterministic priority rules/calibration, assessment versioning and explanatory schema.
- **D-ALERT:** in-app inbox, user preferences, proximity/suppression rules; push provider/key only if push is approved.
- **D-OFFLINE:** Android support level, local SQLite approach, cache freshness and upload retry policy.
- **D-SECURITY:** Supabase RLS/storage rules, server-only secrets, verified auth, upload hardening and rate limits.

These dependency groups are engineering analysis labels, not additional SRS requirements or approved implementations.

## Confirmed decisions and provisional assumptions

**Confirmed product/technology decisions (p.3):** Flutter Android-first; FastAPI/Python; Supabase preferred; PostgreSQL/PostGIS; LangGraph; Groq preferred; Pydantic; email/password plus Google sign-in; unique username; exact GPS private/public location approximate; offline drafts/cache; no disease/outbreak claims.

**Provisional assumptions requiring owner confirmation (p.4):** Pune pilot/demo region; English initial UI; 100m/48h cluster starting values; at least 3 reports from 2 users; priority categories Low/Moderate/High/Insufficient Evidence; in-app alerts required but push provider undecided; approximate public-coordinate precision/method. Keep values configurable and do not hard-code city behavior.

## Approved user reconciliations (2026-12-06)

- **D-006 (India-wide coverage):** Supersedes `ASM-001` (p. 4). EnviroWatch supports locations across all of India from the beginning; remove the Pune pilot assumption from all architecture, configuration, and documentation.
- **D-007 (No hardcoded application data):** All geographical data, markers, counts, hotspots, and risk zones must be retrieved dynamically from the database and calculated from actual submitted reports; clustering thresholds must be centrally configurable; areas without sufficient reports must be marked `insufficient_evidence` (not low risk). Synthetic data is allowed only in isolated tests or explicitly labelled development demos.
- **D-008 (Rewards exclusion):** Reconciles Stitch project screen `24439f8004c64970aa68cc17ee17c497` (*Rewards & Community Contribution*) with SRS pp. 1, 21. The screen is excluded from the hackathon MVP and marked out of scope without deleting it from Stitch.
- **D-009 (Preserve approved Stitch design):** Baseline screen `377d18a0eec640c899dd2f4ec1b2775f` (*AI Analysis Results & Submit*) is retrieved as an immutable visual baseline.
- **D-014 (Core Product Revision — 2026-12-06):** Extends the SRS baseline (`docs/srs.pdf` remains immutable) to add AI reportability screening (`reportable` / `not_reportable` / `uncertain`, non-toxicity `visually_suspected_hazardous` guardrails), human/NGO verification, NGO-managed community cleanup projects with independent funding approval and role/shift-based verified participant compensation (still strictly zero rewards for reporting), and fresh-evidence resolution tracking.

## Open decisions / blockers before relevant implementation

The SRS says these do not prevent creating a development plan, but must be settled before relevant implementation or release (pp.18, 22-23):

- Pilot-region boundary; minimum Android version/target devices.
- Exact Groq vision model, image support, structured-output compatibility, rate limits, cost, and provider credentials.
- Final image format/size/retention and deletion policy.
- Production map/tile provider and use terms/cost.
- Push provider and credentials if enabled.
- Public coordinate generalization precision and threat model.
- Cluster/risk thresholds, evidence weights, calibration dataset and alert radius/suppression.
- Hosting/deployment budget, backup/restore, staging and operational monitoring.
- Applicable Indian privacy/data-protection review, notices, retention and consent before public release.

Do not request all credentials now. Request them only when a relevant approved task needs them.

## Cross-source questions

The PDF is explicitly a draft baseline (p.1), and the user has directed that it is not the only source of truth. No direct SRS contradictions were identified in this first pass. The following questions require product-owner decisions at the relevant planning gate rather than silent assumptions:
1. Is the product name/brand, initial pilot area, English-only language, and Android-only first release confirmed for the first build?
2. Which exact minimum Android version/devices should set UI/performance acceptance?
3. How should manual approximate location work when GPS is unavailable, and what public-coordinate precision is acceptable?
4. What report retention/deletion behavior is required, including account deletion?
5. What evidence and proximity rules should determine alert eligibility and suppression?
6. Should the first milestone include push, or only required in-app alerts?
7. What map provider and terms/cost are acceptable for the pilot?

These answers can be gathered per task; they do not authorize a scope expansion.

## Documented limitations

- The PDF text extractor emitted replacement glyphs for a few quote/bullet characters, but all 23 rendered pages were visually inspected and readable. This analysis paraphrases the PDF; confirm any exact literal string against the rendered source if needed.
- The file is named docs/srs.pdf. It has not been renamed or changed.
- No app implementation, dependency installation, provider integration, or credential use occurred.


