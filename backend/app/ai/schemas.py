"""Versioned Pydantic schemas and non-diagnostic guardrails for AI vision output."""

import re
from typing import Literal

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

FORBIDDEN_DIAGNOSTIC_PATTERNS: tuple[re.Pattern[str], ...] = (
    re.compile(r"\bconfirmed\s+disease\b", re.IGNORECASE),
    re.compile(r"\bdisease\s+confirmed\b", re.IGNORECASE),
    re.compile(r"\bconfirmed\s+outbreak\b", re.IGNORECASE),
    re.compile(r"\boutbreak\b", re.IGNORECASE),
    re.compile(r"\bpathogen\s+confirmed\b", re.IGNORECASE),
    re.compile(r"\bconfirmed\s+pathogen\b", re.IGNORECASE),
    re.compile(r"\bmedical\s+diagnosis\b", re.IGNORECASE),
    re.compile(r"\blab(?:oratory)?\s+diagnosis\b", re.IGNORECASE),
    re.compile(r"\bdiagnosed\s+with\b", re.IGNORECASE),
)

DEFAULT_NON_DIAGNOSTIC_LIMITATION = (
    "Visual inspection only; cannot confirm disease, pathogen presence, or health outcomes."
)


def assert_non_diagnostic_text(text: str, field_name: str) -> None:
    """Reject text containing forbidden diagnostic or outbreak claims."""
    for pattern in FORBIDDEN_DIAGNOSTIC_PATTERNS:
        if pattern.search(text):
            raise ValueError(
                f"{field_name} contains forbidden diagnostic claim matching {pattern.pattern!r}"
            )


class VisualObservation(BaseModel):
    """Single visible environmental hazard observation."""

    category: HazardCategory
    description: str = Field(min_length=1, max_length=1000)
    visual_evidence: list[str] = Field(default_factory=list)
    uncertainty: str = Field(min_length=1, max_length=500)


class AIAnalysisResult(BaseModel):
    """Versioned structured output from the vision analysis workflow."""

    schema_version: Literal["1"] = "1"
    classification_status: ClassificationStatus
    observations: list[VisualObservation] = Field(default_factory=list)
    limitations: list[str] = Field(min_length=1)

    @model_validator(mode="after")
    def validate_non_diagnostic_guardrails(self) -> "AIAnalysisResult":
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
