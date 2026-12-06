"""Deterministic LangGraph vision analysis workflow using Groq."""

import base64
import json
from typing import Any, Literal, TypedDict

import groq
from langgraph.graph import END, START, StateGraph
from pydantic import ValidationError

from app.ai.schemas import AIAnalysisResult
from app.core.config import get_settings

DEFAULT_VISION_TIMEOUT_SECONDS = 30.0

SYSTEM_PROMPT = """You are an environmental hazard visual inspection assistant.
Analyze ONLY what is visibly present in the provided image.
Respond with a single JSON object matching this exact schema:
{
  "schema_version": "1",
  "classification_status": "classified" | "uncertain" | "not_enough_visual_evidence",
  "observations": [
    {
      "category": "garbage_accumulation" | "dead_animal" | "stagnant_water" | "open_sewage" | "open_waste_burning" | "other_uncertain",
      "description": "Concise description of visible environmental condition only",
      "visual_evidence": ["visible cue 1", "visible cue 2"],
      "uncertainty": "Explicit note on what cannot be confirmed from the image"
    }
  ],
  "limitations": ["Visual inspection only; cannot confirm disease, pathogen presence, or health outcomes."]
}
Rules:
- NEVER claim confirmed disease, outbreak, pathogen confirmed, or medical diagnosis.
- If the image is blurry, dark, obstructed, or lacks clear hazard evidence, set classification_status to "not_enough_visual_evidence" or "uncertain" and use "other_uncertain".
- Return valid JSON only."""


class AIWorkflowError(Exception):
    """Base exception for AI vision workflow failures."""


class AIQuotaExhaustedError(AIWorkflowError):
    """Raised when the AI provider returns HTTP 429 rate-limit / quota exhaustion."""

    def __init__(self, message: str, *, retry_after_seconds: float | None = None) -> None:
        super().__init__(message)
        self.retry_after_seconds = retry_after_seconds


class AIProviderUnavailableError(AIWorkflowError):
    """Raised when the AI provider is unconfigured, timed out, or unavailable."""


class AIOutputInvalidError(AIWorkflowError):
    """Raised when the AI provider output fails JSON, schema, or guardrail validation."""


class VisionWorkflowState(TypedDict, total=False):
    """State passed through the deterministic vision LangGraph workflow."""

    sanitized_bytes: bytes
    mime_type: str
    raw_json_text: str | None
    status: Literal["completed", "ai_quota_exhausted", "processing_failed"]
    analysis: AIAnalysisResult | None
    error_code: str | None
    error_message: str | None
    retry_after_seconds: float | None


def _extract_retry_after_seconds(exc: groq.RateLimitError) -> float | None:
    """Parse Retry-After header from a Groq 429 response when present."""
    response = getattr(exc, "response", None)
    headers = getattr(response, "headers", None)
    if not headers:
        return None
    raw_value = headers.get("retry-after") or headers.get("Retry-After")
    if raw_value is None:
        return None
    try:
        parsed = float(raw_value)
        return parsed if parsed >= 0 else None
    except (TypeError, ValueError):
        return None


def _build_data_url(sanitized_bytes: bytes, mime_type: str) -> str:
    """Encode sanitized image bytes as an RFC 2397 base64 data URL."""
    encoded = base64.b64encode(sanitized_bytes).decode("ascii")
    return f"data:{mime_type};base64,{encoded}"


def build_vision_workflow(
    *,
    client: Any,
    model: str,
    timeout_seconds: float = DEFAULT_VISION_TIMEOUT_SECONDS,
):
    """Build and compile the deterministic single-call LangGraph vision workflow."""

    async def call_groq_vision(state: VisionWorkflowState) -> VisionWorkflowState:
        sanitized_bytes = state.get("sanitized_bytes")
        mime_type = state.get("mime_type")
        if not sanitized_bytes or not mime_type:
            return {
                "status": "processing_failed",
                "error_code": "AI_OUTPUT_INVALID",
                "error_message": "Missing sanitized image bytes or mime_type",
            }

        data_url = _build_data_url(sanitized_bytes, mime_type)
        messages = [
            {"role": "system", "content": SYSTEM_PROMPT},
            {
                "role": "user",
                "content": [
                    {
                        "type": "text",
                        "text": "Inspect this image for visible environmental hazards and return JSON only.",
                    },
                    {"type": "image_url", "image_url": {"url": data_url}},
                ],
            },
        ]

        try:
            completion = await client.chat.completions.create(
                model=model,
                messages=messages,
                response_format={"type": "json_object"},
                temperature=0.0,
                timeout=timeout_seconds,
            )
        except groq.RateLimitError as exc:
            retry_after = _extract_retry_after_seconds(exc)
            return {
                "status": "ai_quota_exhausted",
                "error_code": "AI_QUOTA_EXHAUSTED",
                "error_message": "Groq vision quota or rate limit exceeded",
                "retry_after_seconds": retry_after,
            }
        except (groq.APITimeoutError, groq.APIConnectionError, groq.APIError, TimeoutError) as exc:
            return {
                "status": "processing_failed",
                "error_code": "AI_PROVIDER_UNAVAILABLE",
                "error_message": f"Groq vision request failed: {type(exc).__name__}",
            }

        choices = getattr(completion, "choices", None) or []
        content = choices[0].message.content if choices and choices[0].message else None
        if not isinstance(content, str) or not content.strip():
            return {
                "status": "processing_failed",
                "error_code": "AI_OUTPUT_INVALID",
                "error_message": "Groq vision returned empty response content",
            }

        return {"raw_json_text": content}

    async def validate_ai_output(state: VisionWorkflowState) -> VisionWorkflowState:
        raw_text = state.get("raw_json_text") or ""
        try:
            payload = json.loads(raw_text)
            validated = AIAnalysisResult.model_validate(payload)
        except (json.JSONDecodeError, ValidationError, TypeError, ValueError) as exc:
            return {
                "status": "processing_failed",
                "analysis": None,
                "error_code": "AI_OUTPUT_INVALID",
                "error_message": f"Invalid AI analysis output: {exc}",
            }

        return {
            "status": "completed",
            "analysis": validated,
            "error_code": None,
            "error_message": None,
        }

    def route_after_vision_call(state: VisionWorkflowState) -> str:
        if state.get("error_code") or not state.get("raw_json_text"):
            return END
        return "validate_ai_output"

    graph = StateGraph(VisionWorkflowState)
    graph.add_node("call_groq_vision", call_groq_vision)
    graph.add_node("validate_ai_output", validate_ai_output)
    graph.add_edge(START, "call_groq_vision")
    graph.add_conditional_edges(
        "call_groq_vision",
        route_after_vision_call,
        {"validate_ai_output": "validate_ai_output", END: END},
    )
    graph.add_edge("validate_ai_output", END)
    return graph.compile()


def raise_for_workflow_error(state: VisionWorkflowState) -> AIAnalysisResult:
    """Return validated AIAnalysisResult or raise a typed AIWorkflowError."""
    status = state.get("status")
    if status == "completed" and state.get("analysis") is not None:
        return state["analysis"]

    error_code = state.get("error_code")
    message = state.get("error_message") or "AI vision analysis failed"
    if status == "ai_quota_exhausted" or error_code == "AI_QUOTA_EXHAUSTED":
        raise AIQuotaExhaustedError(
            message,
            retry_after_seconds=state.get("retry_after_seconds"),
        )
    if error_code == "AI_OUTPUT_INVALID":
        raise AIOutputInvalidError(message)
    raise AIProviderUnavailableError(message)


async def run_vision_analysis(
    sanitized_bytes: bytes,
    mime_type: str,
    *,
    client: Any | None = None,
    model: str | None = None,
    timeout_seconds: float = DEFAULT_VISION_TIMEOUT_SECONDS,
) -> VisionWorkflowState:
    """Run the deterministic vision analysis workflow on sanitized image bytes."""
    settings = get_settings()
    resolved_model = model or settings.GROQ_VISION_MODEL
    if not resolved_model:
        return {
            "status": "processing_failed",
            "analysis": None,
            "error_code": "AI_PROVIDER_UNAVAILABLE",
            "error_message": "GROQ_VISION_MODEL is not configured",
        }

    resolved_client = client
    if resolved_client is None:
        api_key = settings.GROQ_API_KEY.get_secret_value() if settings.GROQ_API_KEY else None
        if not api_key:
            return {
                "status": "processing_failed",
                "analysis": None,
                "error_code": "AI_PROVIDER_UNAVAILABLE",
                "error_message": "GROQ_API_KEY is not configured",
            }
        resolved_client = groq.AsyncGroq(
            api_key=api_key,
            max_retries=0,
            timeout=timeout_seconds,
        )

    workflow = build_vision_workflow(
        client=resolved_client,
        model=resolved_model,
        timeout_seconds=timeout_seconds,
    )
    return await workflow.ainvoke(
        {
            "sanitized_bytes": sanitized_bytes,
            "mime_type": mime_type,
        }
    )
