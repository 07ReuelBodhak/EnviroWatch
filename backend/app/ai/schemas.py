"""Versioned Pydantic schemas and non-diagnostic guardrails for AI vision output."""

import re
from typing import Any, Literal

from pydantic import BaseModel, Field, model_validator

HazardCategory = Literal[
    "garbage_accumulation",
    "dead_animal",
    "stagnant_water",
    "open_sewage",
    "open_waste_burning",
    "other_uncertain",
]

ClassificationStatus = Literal[
    "classified",
    "uncertain",
    "not_enough_visual_evidence",
]

Reportability = Literal["reportable", "not_reportable", "uncertain"]

HazardCertainty = Literal[
    "standard_observable",
    "visually_suspected_hazardous",
    "ambiguous_requires_human_review",
]

AIConfidence = Literal["low", "medium", "high"]

EnvironmentalSeverity = Literal["insignificant", "low", "moderate", "high", "unknown"]

WasteRegulatoryHint = Literal[
    "ordinary_solid_waste",
    "suspected_hazardous_or_chemical",
    "suspected_biomedical",
    "suspected_ewaste_or_battery",
    "water_or_sewage_hazard",
    "other_uncertain",
]

FORBIDDEN_DIAGNOSTIC_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"\bconfirmed\s+disease\b", re.IGNORECASE),
    re.compile(r"\bdisease\s+confirmed\b", re.IGNORECASE),
    re.compile(r"\bdisease\s+detected\b", re.IGNORECASE),
    re.compile(r"\bconfirmed\s+outbreak\b", re.IGNORECASE),
    re.compile(r"\boutbreak\b", re.IGNORECASE),
    re.compile(r"\bpathogen\s+confirmed\b", re.IGNORECASE),
    re.compile(r"\bconfirmed\s+pathogen\b", re.IGNORECASE),
    re.compile(r"\bmedical\s+diagnosis\b", re.IGNORECASE),
    re.compile(r"\blab(?:oratory)?\s+diagnosis\b", re.IGNORECASE),
    re.compile(r"\bdiagnosed\s+with\b", re.IGNORECASE),
    re.compile(r"\bconfirmed\s+toxic\b", re.IGNORECASE),
    re.compile(r"\bconfirmed_toxic\b", re.IGNORECASE),
    re.compile(r"\bconfirmed\s+chemical\b", re.IGNORECASE),
    re.compile(r"\bverified\s+poison\b", re.IGNORECASE),
    re.compile(r"\blab[-\s]?confirmed\b", re.IGNORECASE),
    re.compile(r"\bofficial\s+regulatory\s+classification\b", re.IGNORECASE),
)

FORBIDDEN_AI_CLAIM_PATTERNS = FORBIDDEN_DIAGNOSTIC_PATTERNS

DEFAULT_NON_DIAGNOSTIC_LIMITATION = (
    "Visual inspection only; cannot confirm disease, pathogen presence, or health outcomes."
)

DEFAULT_V2_LIMITATIONS: tuple[str, ...] = (
    DEFAULT_NON_DIAGNOSTIC_LIMITATION,
    "Visual inspection only; cannot confirm chemical toxicity, composition, or formal statutory waste status.",
)


def assert_non_diagnostic_text(text: str, field_name: str) -> None:
    """Reject text containing forbidden diagnostic, outbreak, or toxicity claims."""
    for pattern in FORBIDDEN_DIAGNOSTIC_PATTERNS:
        if pattern.search(text):
            raise ValueError(
                f"{field_name} contains forbidden AI claim matching {pattern.pattern!r}"
            )


class VisualObservationV1(BaseModel):
    """Single visible environmental hazard observation (schema v1)."""

    category: HazardCategory
    description: str = Field(min_length=1, max_length=1000)
    visual_evidence: list[str] = Field(default_factory=list)
    uncertainty: str = Field(min_length=1, max_length=500)


class AIAnalysisResultV1(BaseModel):
    """Versioned structured output from the vision analysis workflow (schema v1)."""

    schema_version: Literal["1"] = "1"
    classification_status: ClassificationStatus
    observations: list[VisualObservationV1] = Field(default_factory=list)
    limitations: list[str] = Field(min_length=1)

    @model_validator(mode="after")
    def validate_non_diagnostic_guardrails(self) -> "AIAnalysisResultV1":
        """Ensure no observation or limitation claims confirmed disease or diagnosis."""
        for idx, obs in enumerate(self.observations):
            assert_non_diagnostic_text(obs.description, f"observations[{idx}].description")
            assert_non_diagnostic_text(obs.uncertainty, f"observations[{idx}].uncertainty")
            for ev_idx, evidence in enumerate(obs.visual_evidence):
                assert_non_diagnostic_text(
                    evidence, f"observations[{idx}].visual_evidence[{ev_idx}]"
                )
        for idx, limitation in enumerate(self.limitations):
            assert_non_diagnostic_text(limitation, f"limitations[{idx}]")
        return self


class VisualObservationV2(BaseModel):
    """Single visible environmental hazard observation (schema v2)."""

    category: HazardCategory
    visible_material: str = Field(default="", max_length=500)
    description: str = Field(min_length=1, max_length=1000)
    approximate_scale: str = Field(default="unclear", max_length=100)
    improper_disposal_indicators: list[str] = Field(default_factory=list)
    exposure_pathways: list[str] = Field(default_factory=list)
    hazardous_indicators: list[str] = Field(default_factory=list)
    uncertainty: str = Field(min_length=1, max_length=500)


class AIAnalysisResultV2(BaseModel):
    """Versioned structured output from the vision analysis workflow (schema v2)."""

    schema_version: Literal["2"] = "2"
    classification_status: ClassificationStatus
    reportability: Reportability
    hazard_certainty: HazardCertainty
    ai_confidence: AIConfidence
    environmental_severity: EnvironmentalSeverity
    waste_regulatory_hint: WasteRegulatoryHint = "other_uncertain"
    requires_human_review: bool
    screening_explanation: str = Field(min_length=1, max_length=1000)
    observations: list[VisualObservationV2] = Field(default_factory=list)
    limitations: list[str] = Field(
        default_factory=lambda: list(DEFAULT_V2_LIMITATIONS),
        min_length=1,
    )

    @model_validator(mode="after")
    def validate_non_diagnostic_guardrails(self) -> "AIAnalysisResultV2":
        """Ensure no field claims confirmed disease, toxicity, or official classification."""
        assert_non_diagnostic_text(self.screening_explanation, "screening_explanation")
        for idx, obs in enumerate(self.observations):
            assert_non_diagnostic_text(
                obs.visible_material, f"observations[{idx}].visible_material"
            )
            assert_non_diagnostic_text(obs.description, f"observations[{idx}].description")
            assert_non_diagnostic_text(
                obs.approximate_scale, f"observations[{idx}].approximate_scale"
            )
            assert_non_diagnostic_text(obs.uncertainty, f"observations[{idx}].uncertainty")
            for list_name in (
                "improper_disposal_indicators",
                "exposure_pathways",
                "hazardous_indicators",
            ):
                for item_idx, item in enumerate(getattr(obs, list_name)):
                    assert_non_diagnostic_text(
                        item, f"observations[{idx}].{list_name}[{item_idx}]"
                    )
        for idx, limitation in enumerate(self.limitations):
            assert_non_diagnostic_text(limitation, f"limitations[{idx}]")
        return self


VisualObservation = VisualObservationV2
AIAnalysisResult = AIAnalysisResultV2


def parse_ai_analysis_result(raw: dict[str, Any]) -> AIAnalysisResultV1 | AIAnalysisResultV2:
    """Parse a stored or raw AI analysis dict into V1 or V2 schema."""
    if isinstance(raw, dict) and raw.get("schema_version") == "1":
        return AIAnalysisResultV1.model_validate(raw)
    return AIAnalysisResultV2.model_validate(raw)
