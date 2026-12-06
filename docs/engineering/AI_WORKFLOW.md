# AI Workflow

Status: **PROPOSED FOR APPROVAL (`ARCH-001`)** — Aligned with `docs/srs.pdf` (Sections 4.3, 4.6, 7.4, 7.5), `ARCHITECTURE.md`, `DATA_MODEL.md`, and `API_CONTRACTS.md`.

> **Core Boundary:** LangGraph orchestrates a **deterministic, stateful workflow** (`StateGraph`), not autonomous agents. The LLM **never** queries PostgreSQL, alters permissions, chooses an unconstrained risk score, publishes alerts, or claims confirmed disease/pathogen/outbreak (`FR-AI-007`, `FR-RISK-004`, `FR-RISK-007`).

## 1. Groq Vision Model & Structured Output Strategy

Per official Groq documentation (`console.groq.com/docs/vision`, `console.groq.com/docs/structured-outputs`):
- **Provider:** Groq Python SDK (`groq`), invoked **server-side only** (`GROQ_API_KEY` never in Flutter).
- **Configured Vision Model (`GROQ_VISION_MODEL=qwen/qwen3.8-27b`):** Verified accessible on the project Groq account.
- **Single-Call Quota Protection:** Exactly one Vision inference call per accepted, non-duplicate image (`max_retries=0`, explicit timeout). The optional second `gpt-oss-120b` rationale call is removed from the MVP workflow; presentation text and risk rationales are generated deterministically in Python (`risk_service.py`).
- **429 / Quota Handling:** Groq `429` responses respect `Retry-After` headers where available, never auto-retry repeatedly or silently switch models, and return `429 AI_QUOTA_EXHAUSTED`.
- **Structured Output Mode (`TD-002`):** Uses `response_format={"type": "json_object"}` + strict Pydantic v2 validation (`AIAnalysisResult`) and non-diagnostic guardrail checks in Python, with recoverable `processing_failed` handling (`FR-AI-008`).

## 2. LangGraph `StateGraph` Pipeline & Pre-AI Deduplication

```
START
  -> validate_and_sanitize_image   (streamed size check, magic bytes, Pillow decode, EXIF orient/strip, color preserved)
  -> layered_fingerprint_dedup     (original_sha256, canonical_pixel_sha256, pHash, crop-resistant hash; global + exact-geo check; short-lived reservation)
  -> [if DUPLICATE_REPORT / IMAGE_REUSE_SUSPECTED / POSSIBLE_DUPLICATE] -> 409 controlled response (NO Groq, NO Storage)
  -> upload_private_storage        (sanitized color bytes -> private report-media bucket, outside DB lock)
  -> call_groq_vision              (qwen/qwen3.8-27b, 1 call, base64 data URL, no user_description, timeout)
  -> validate_ai_output            (Pydantic v2 schema + forbidden diagnostic-claim check)
  -> [if invalid/unavailable] -> mark_recoverable_failure -> END
  -> [if valid] -> persist_ai_analysis & image_fingerprints -> END
```

And on report submission (`POST /api/v1/reports`):
```
START
  -> spatial_candidate_query       (PostGIS ST_DWithin using configured radius_m & window_hours)
  -> deterministic_cluster_eval    (deduplicate by idempotency_key, check category relatedness & distinct users)
  -> deterministic_risk_priority   (compute low / moderate / high / insufficient_evidence)
  -> optional_constrained_summary  (LLM formats cautious rationale ONLY from validated DB facts; fallback template if AI unavailable)
  -> persist_assessment_and_alerts (save versioned risk_assessments + opted-in in-app notifications)
END
```

## 3. Versioned Pydantic AI Response Contract (`schema_version = "2"`, `D-014`)

```python
class VisualObservation(BaseModel):
    category: Literal[
        "garbage_accumulation",
        "dead_animal",
        "stagnant_water",
        "open_sewage",
        "open_waste_burning",
        "other_uncertain",
    ]
    visible_material: str        # visible material or waste type only
    description: str             # observable evidence only
    approximate_scale: str       # isolated_small | moderate_pile | widespread_dumping | unclear
    improper_disposal_indicators: list[str]  # mixed, dumped, leaking, drain_obstruction, near_water_body
    exposure_pathways: list[str]
    hazardous_indicators: list[str]  # e.g. batteries, e-waste, sharps, unlabeled chemical drums
    uncertainty: str

class AIAnalysisResult(BaseModel):
    schema_version: Literal["2"] = "2"
    classification_status: Literal["classified", "uncertain", "not_enough_visual_evidence"]
    reportability: Literal["reportable", "not_reportable", "uncertain"]
    hazard_certainty: Literal[
        "standard_observable",
        "visually_suspected_hazardous",
        "ambiguous_requires_human_review",
    ]  # NEVER "confirmed_toxic"
    ai_confidence: Literal["low", "medium", "high"]  # visual certainty ONLY
    environmental_severity: Literal["insignificant", "low", "moderate", "high", "unknown"]
    waste_regulatory_hint: Literal[
        "ordinary_solid_waste",
        "suspected_hazardous_or_chemical",
        "suspected_biomedical",
        "suspected_ewaste_or_battery",
        "water_or_sewage_hazard",
        "other_uncertain",
    ]  # informational Indian waste-rule context; never an official regulatory classification
    requires_human_review: bool
    screening_explanation: str
    observations: list[VisualObservation]
    limitations: list[str]  # non-diagnostic, non-toxicity, non-official-classification caveats
```

### Reportability Screening & Deterministic Gating (`D-014`)
- **`reportable`**: Meaningful waste accumulation, drain/waterway obstruction, illegal dumping, `visually_suspected_hazardous` (batteries, e-waste, chemical drums, leaking unknown liquids, sharps), or existing hazards (`open_sewage`, significant `stagnant_water`, `dead_animal`, `open_waste_burning`). Eligible for `submitted` -> clustering -> risk mapping -> NGO verification.
- **`not_reportable`**: Isolated wrappers, minor roadside litter, or normal household waste without meaningful environmental impact. Saved as `not_reportable` with a polite `screening_explanation`; **never** enters `incident_clusters`, `risk_assessments`, hotspots, or cleanup funding.
- **`uncertain`**: Poor image quality, unknown substances, or ambiguous suspected hazards. Routed to `pending_human_review` (`requires_human_review = true`); **never** auto-marked safe/non-hazardous and **never** enters `active` hotspots until human/NGO verification.
- **Anti-toxicity & non-diagnostic guardrails:** Output validators reject `confirmed toxic`, `confirmed chemical`, `verified poison`, `lab-confirmed`, `official regulatory classification`, `confirmed disease`, `outbreak`, and `pathogen confirmed`. AI confidence is kept strictly separate from environmental severity, and deterministic Python rules still own final cluster risk priority.

## 4. Deterministic Clustering & Risk Rules (`FR-CLUSTER`, `FR-RISK`, `D-007`)

All thresholds live in centralized backend configuration (`Settings`, never scattered constants):
- **Initial configurable defaults (SRS `ASM-003`..`ASM-005`):**
  - `CLUSTER_RADIUS_METRES = 100`
  - `CLUSTER_WINDOW_HOURS = 48`
  - `HOTSPOT_MIN_REPORTS = 3`
  - `HOTSPOT_MIN_DISTINCT_USERS = 2`
- **Category relatedness (`FR-CLUSTER-006`, `FR-CLUSTER-009`):** Nearby reports only cluster when they share the same `hazard_category` or belong to an explicitly documented related pair (e.g., `stagnant_water` + `open_sewage`); unrelated categories within 100 m remain separate.
- **Insufficient-evidence rule (`D-007`, `FR-RISK-008`):** Any area/cluster below `HOTSPOT_MIN_REPORTS` or `HOTSPOT_MIN_DISTINCT_USERS`, or where all contributing reports are `other_uncertain` / `not_enough_visual_evidence`, is assigned `insufficient_evidence` — **never** `low`.
- **Deterministic priority:** `low`, `moderate`, or `high` is computed strictly by documented Python rules over hazard base weight, distinct-user count, recency, and co-occurring related hazards (`rule_version` recorded on every `risk_assessments` row).
- **Non-diagnostic guardrail:** Output validators reject/replace phrases claiming confirmed pathogens, lab diagnosis, or disease outbreaks (`FR-AI-007`, `FR-RISK-007`, `FR-ALERT-004`).
