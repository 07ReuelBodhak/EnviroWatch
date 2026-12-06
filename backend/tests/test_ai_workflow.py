"""Tests for Pydantic AI schemas, non-diagnostic guardrails, and LangGraph workflow."""

import json
from types import SimpleNamespace

import groq
import httpx
import pytest
from pydantic import ValidationError

from app.ai.schemas import AIAnalysisResult, DEFAULT_NON_DIAGNOSTIC_LIMITATION
from app.ai.workflow import (
    AIOutputInvalidError,
    AIProviderUnavailableError,
    AIQuotaExhaustedError,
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


def _valid_payload() -> dict:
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


def test_schema_rejects_forbidden_diagnostic_claims() -> None:
    for forbidden in (
        "confirmed disease",
        "outbreak",
        "pathogen confirmed",
        "confirmed pathogen",
        "medical diagnosis",
    ):
        payload = _valid_payload()
        payload["observations"][0]["description"] = f"Visible waste with {forbidden} in area."
        with pytest.raises(ValidationError):
            AIAnalysisResult.model_validate(payload)


@pytest.mark.anyio
async def test_workflow_succeeds_with_single_groq_vision_call() -> None:
    async def ok_handler(**kwargs):
        content = json.dumps(_valid_payload())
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
    assert state["analysis"].observations[0].category == "stagnant_water"
    assert len(client.completions.calls) == 1
    call = client.completions.calls[0]
    assert call["model"] == "qwen/qwen3.8-27b"
    assert call["response_format"] == {"type": "json_object"}
    assert call["timeout"] == 12.0
    assert raise_for_workflow_error(state) == state["analysis"]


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
