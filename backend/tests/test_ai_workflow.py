"""Tests for Pydantic AI schemas, non-diagnostic guardrails, and LangGraph workflow."""

import json
from types import SimpleNamespace

import groq
import httpx
import pytest
from pydantic import ValidationError

from app.ai.schemas import (
    AIAnalysisResultV1,
    AIAnalysisResultV2,
    DEFAULT_NON_DIAGNOSTIC_LIMITATION,
    DEFAULT_V2_LIMITATIONS,
    parse_ai_analysis_result,
)
from app.ai.workflow import (
    AIOutputInvalidError,
    AIProviderUnavailableError,
    AIQuotaExhaustedError,
    SYSTEM_PROMPT,
    raise_for_workflow_error,
    run_vision_analysis,
)


class FakeCompletions:
    """Mock async chat.completions supporting call counting and scripted responses."""

    def __init__(self, handler) -> None:
        self._handler = handler
        self.calls: list[dict] = []

    async def create(self, **kwargs):
        self.calls.append(kwargs)
        return await self._handler(**kwargs)


class FakeAsyncGroq:
    """Minimal mock of groq.AsyncGroq."""

    def __init__(self, handler) -> None:
        self.completions = FakeCompletions(handler)
        self.chat = SimpleNamespace(completions=self.completions)


def _valid_v1_payload() -> dict:
    return {
        "schema_version": "1",
        "classification_status": "classified",
        "observations": [
            {
                "category": "stagnant_water",
                "description": "Standing dark water pooled along an unpaved roadside.",
                "visual_evidence": ["reflective dark surface", "muddy edges"],
                "uncertainty": "Depth and water source cannot be confirmed from a single photo.",
            }
        ],
        "limitations": [DEFAULT_NON_DIAGNOSTIC_LIMITATION],
    }


def _valid_v2_payload(**overrides) -> dict:
    payload = {
        "schema_version": "2",
        "classification_status": "classified",
        "reportability": "reportable",
        "hazard_certainty": "standard_observable",
        "ai_confidence": "high",
        "environmental_severity": "moderate",
        "waste_regulatory_hint": "water_or_sewage_hazard",
        "requires_human_review": False,
        "screening_explanation": "Standing dark water pooled near a residential walkway.",
        "observations": [
            {
                "category": "stagnant_water",
                "visible_material": "dark standing water",
                "description": "Standing dark water pooled along an unpaved roadside.",
                "approximate_scale": "moderate_pile",
                "improper_disposal_indicators": ["drain_obstruction"],
                "exposure_pathways": ["standing_water_vector_habitat"],
                "hazardous_indicators": [],
                "uncertainty": "Depth and water source cannot be confirmed from a single photo.",
            }
        ],
        "limitations": list(DEFAULT_V2_LIMITATIONS),
    }
    payload.update(overrides)
    return payload


def test_parse_ai_analysis_result_v1_and_v2_compatibility() -> None:
    parsed_v1 = parse_ai_analysis_result(_valid_v1_payload())
    assert isinstance(parsed_v1, AIAnalysisResultV1)
    assert parsed_v1.schema_version == "1"

    parsed_v2 = parse_ai_analysis_result(_valid_v2_payload())
    assert isinstance(parsed_v2, AIAnalysisResultV2)
    assert parsed_v2.schema_version == "2"

    v2_without_version = _valid_v2_payload()
    v2_without_version.pop("schema_version")
    parsed_default = parse_ai_analysis_result(v2_without_version)
    assert isinstance(parsed_default, AIAnalysisResultV2)
    assert parsed_default.schema_version == "2"


def test_v2_schema_rejects_forbidden_diagnostic_and_toxicity_claims() -> None:
    for forbidden in (
        "confirmed disease",
        "disease detected",
        "outbreak",
        "pathogen confirmed",
        "confirmed pathogen",
        "medical diagnosis",
        "confirmed toxic",
        "confirmed_toxic",
        "confirmed chemical",
        "verified poison",
        "lab-confirmed",
        "official regulatory classification",
    ):
        payload = _valid_v2_payload()
        payload["observations"][0]["description"] = f"Visible waste with {forbidden} in area."
        with pytest.raises(ValidationError):
            AIAnalysisResultV2.model_validate(payload)

        explanation_payload = _valid_v2_payload(
            screening_explanation=f"Assessment notes {forbidden} at the site."
        )
        with pytest.raises(ValidationError):
            AIAnalysisResultV2.model_validate(explanation_payload)


def test_system_prompt_treats_image_text_as_untrusted_data() -> None:
    assert "untrusted data" in SYSTEM_PROMPT.lower()
    assert '"schema_version": "2"' in SYSTEM_PROMPT


@pytest.mark.anyio
async def test_workflow_succeeds_with_single_groq_vision_call() -> None:
    async def ok_handler(**kwargs):
        content = json.dumps(_valid_v2_payload())
        return SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content=content))]
        )

    client = FakeAsyncGroq(ok_handler)
    state = await run_vision_analysis(
        b"fake-sanitized-jpeg-bytes",
        "image/jpeg",
        client=client,
        model="qwen/qwen3.8-27b",
        timeout_seconds=12.0,
    )

    assert state["status"] == "completed"
    assert state["analysis"] is not None
    assert isinstance(state["analysis"], AIAnalysisResultV2)
    assert state["analysis"].observations[0].category == "stagnant_water"
    assert len(client.completions.calls) == 1
    call = client.completions.calls[0]
    assert call["model"] == "qwen/qwen3.8-27b"
    assert call["response_format"] == {"type": "json_object"}
    assert call["timeout"] == 12.0
    assert raise_for_workflow_error(state) == state["analysis"]


@pytest.mark.anyio
@pytest.mark.parametrize(
    "payload_overrides",
    [
        {
            "reportability": "not_reportable",
            "hazard_certainty": "visually_suspected_hazardous",
            "requires_human_review": False,
        },
        {
            "reportability": "not_reportable",
            "hazard_certainty": "standard_observable",
            "requires_human_review": False,
            "observations": [
                {
                    "category": "garbage_accumulation",
                    "visible_material": "mixed waste with leaking batteries",
                    "description": "Small pile of waste with corroded batteries.",
                    "approximate_scale": "isolated_small",
                    "improper_disposal_indicators": ["leaking"],
                    "exposure_pathways": ["soil_contact"],
                    "hazardous_indicators": ["batteries"],
                    "uncertainty": "Chemical leakage cannot be confirmed visually.",
                }
            ],
        },
        {
            "reportability": "not_reportable",
            "classification_status": "uncertain",
            "hazard_certainty": "ambiguous_requires_human_review",
            "requires_human_review": False,
        },
    ],
)
async def test_workflow_deterministic_override_prevents_false_negative_not_reportable(
    payload_overrides: dict,
) -> None:
    async def handler(**kwargs):
        content = json.dumps(_valid_v2_payload(**payload_overrides))
        return SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content=content))]
        )

    client = FakeAsyncGroq(handler)
    state = await run_vision_analysis(
        b"fake-bytes",
        "image/jpeg",
        client=client,
        model="qwen/qwen3.8-27b",
    )

    assert state["status"] == "completed"
    analysis = state["analysis"]
    assert analysis is not None
    assert analysis.reportability == "uncertain"
    assert analysis.requires_human_review is True


@pytest.mark.anyio
async def test_workflow_keeps_reportable_high_severity_classified_as_reportable() -> None:
    async def handler(**kwargs):
        content = json.dumps(
            _valid_v2_payload(
                classification_status="classified",
                reportability="reportable",
                environmental_severity="high",
                requires_human_review=False,
            )
        )
        return SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content=content))]
        )

    client = FakeAsyncGroq(handler)
    state = await run_vision_analysis(
        b"fake-bytes",
        "image/jpeg",
        client=client,
        model="qwen/qwen3.8-27b",
    )

    assert state["status"] == "completed"
    analysis = state["analysis"]
    assert analysis is not None
    assert analysis.reportability == "reportable"
    assert analysis.environmental_severity == "high"
    assert analysis.requires_human_review is False


@pytest.mark.anyio
async def test_workflow_handles_429_rate_limit_without_retrying() -> None:
    async def rate_limit_handler(**kwargs):
        request = httpx.Request("POST", "https://api.groq.com/openai/v1/chat/completions")
        response = httpx.Response(429, headers={"retry-after": "45"}, request=request)
        raise groq.RateLimitError("Rate limit exceeded", response=response, body=None)

    client = FakeAsyncGroq(rate_limit_handler)
    state = await run_vision_analysis(
        b"fake-bytes",
        "image/png",
        client=client,
        model="qwen/qwen3.8-27b",
    )

    assert len(client.completions.calls) == 1
    assert state["status"] == "ai_quota_exhausted"
    assert state["error_code"] == "AI_QUOTA_EXHAUSTED"
    assert state["retry_after_seconds"] == 45.0
    with pytest.raises(AIQuotaExhaustedError) as exc_info:
        raise_for_workflow_error(state)
    assert exc_info.value.retry_after_seconds == 45.0


@pytest.mark.anyio
async def test_workflow_handles_timeout_and_invalid_json_safely() -> None:
    async def timeout_handler(**kwargs):
        request = httpx.Request("POST", "https://api.groq.com/openai/v1/chat/completions")
        raise groq.APITimeoutError(request=request)

    timeout_client = FakeAsyncGroq(timeout_handler)
    timeout_state = await run_vision_analysis(
        b"fake-bytes",
        "image/webp",
        client=timeout_client,
        model="qwen/qwen3.8-27b",
    )
    assert timeout_state["status"] == "processing_failed"
    assert timeout_state["error_code"] == "AI_PROVIDER_UNAVAILABLE"
    with pytest.raises(AIProviderUnavailableError):
        raise_for_workflow_error(timeout_state)

    async def bad_json_handler(**kwargs):
        return SimpleNamespace(
            choices=[SimpleNamespace(message=SimpleNamespace(content="{not-valid-json"))]
        )

    invalid_client = FakeAsyncGroq(bad_json_handler)
    invalid_state = await run_vision_analysis(
        b"fake-bytes",
        "image/jpeg",
        client=invalid_client,
        model="qwen/qwen3.8-27b",
    )
    assert invalid_state["status"] == "processing_failed"
    assert invalid_state["error_code"] == "AI_OUTPUT_INVALID"
    with pytest.raises(AIOutputInvalidError):
        raise_for_workflow_error(invalid_state)
