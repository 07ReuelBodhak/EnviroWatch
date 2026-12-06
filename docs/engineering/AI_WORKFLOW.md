# AI Workflow

Status: **PROPOSED FOR APPROVAL (`ARCH-001`)** — Aligned with `docs/srs.pdf` (Sections 4.3, 4.6, 7.4, 7.5), `ARCHITECTURE.md`, `DATA_MODEL.md`, and `API_CONTRACTS.md`.

> **Core Boundary:** LangGraph orchestrates a **deterministic, stateful workflow** (`StateGraph`), not autonomous agents. The LLM **never** queries PostgreSQL, alters permissions, chooses an unconstrained risk score, publishes alerts, or claims confirmed disease/pathogen/outbreak (`FR-AI-007`, `FR-RISK-004`, `FR-RISK-007`).

## 1. Groq Vision Model & Structured Output Strategy

Per official Groq documentation (`console.groq.com/docs/vision`, `console.groq.com/docs/structured-outputs`):
- **Provider:** Groq Python SDK (`groq`), invoked **server-side only** (`GROQ_API_KEY` never in Flutter).
- **Candidate Vision Models (configured via env `GROQ_VISION_MODEL`, never hard-coded):**
  - `meta-llama/llama-4-scout-17b-16e-instruct` (fast multimodal inference)
  - `meta-llama/llama-4-maverick-17b-128e-instruct` (higher-capacity multimodal reasoning)
- **Structured Output Mode (`TD-002`):**
  - Strict JSON Schema mode (`response_format={"type": "json_schema", "json_schema": {..., "strict": true}}`) is supported only on select Groq models.
  - At implementation/credential verification time, test whether the chosen model supports `strict: true` with multimodal image inputs; otherwise use `strict: false` / `json_object` mode and enforce **strict Pydantic v2 validation** in Python with bounded retry/recoverable `processing_failed` handling (`FR-AI-008`).

## 2. LangGraph `StateGraph` Pipeline

```
START
  -> validate_and_sanitize_image   (magic bytes, Pillow decode, max size, strip EXIF GPS)
  -> call_groq_vision              (base64 data URL, constrained non-diagnostic prompt, timeout)
  -> validate_ai_output            (Pydantic v2 schema + forbidden diagnostic-claim check)
  -> [if invalid/unavailable] -> mark_recoverable_failure -> END
  -> [if valid] -> persist_ai_analysis -> END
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

## 3. Versioned Pydantic AI Response Contract (`schema_version = "1"`)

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
    description: str  # visible condition only
    visual_evidence: list[str]
    uncertainty: str

class AIAnalysisResult(BaseModel):
    schema_version: Literal["1"] = "1"
    classification_status: Literal[
        "classified",
        "uncertain",
        "not_enough_visual_evidence",
    ]
    observations: list[VisualObservation]
    limitations: list[str]  # must include non-diagnostic caveat
```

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
