"""FastAPI application routes for the NEO AI inference service."""

from __future__ import annotations

import hmac
from typing import Optional

from fastapi import FastAPI, Header, HTTPException

from .config import InferenceSettings
from .model_loader import MULTILINGUAL_SYSTEM_PROMPT, ModelManager
from .schemas import GenerateRequest, GenerateResponse, HealthResponse

settings = InferenceSettings.from_env()
model_manager = ModelManager(settings=settings)

app = FastAPI(
    title="NEO AI Inference Service",
    description="FastAPI service for Qwen/Qwen3-1.7B with NEO multilingual LoRA adapter.",
    version="0.1.0",
)


def _verify_api_key(x_api_key: Optional[str]) -> None:
    expected = settings.inference_api_key
    if not expected:
        return
    if not x_api_key or not hmac.compare_digest(x_api_key, expected):
        raise HTTPException(status_code=401, detail="Invalid or missing X-API-Key")


def _build_messages(payload: GenerateRequest) -> list[dict[str, str]]:
    if payload.messages:
        trimmed = [{"role": m.role, "content": m.content} for m in payload.messages[-12:]]
        if trimmed and trimmed[0]["role"] == "system":
            return trimmed
        return [{"role": "system", "content": MULTILINGUAL_SYSTEM_PROMPT}, *trimmed]

    history_turns = [
        {"role": m.role, "content": m.content}
        for m in payload.history[-12:]
        if m.role in ("user", "assistant")
    ]
    return [
        {"role": "system", "content": MULTILINGUAL_SYSTEM_PROMPT},
        *history_turns,
        {"role": "user", "content": (payload.prompt or "").strip()},
    ]


@app.get("/")
def get_root() -> dict[str, str]:
    """Basic service identification endpoint."""
    return {
        "service": "NEO AI Inference Service",
        "status": "configured",
        "base_model": settings.base_model_id,
    }


@app.get("/health", response_model=HealthResponse)
def get_health() -> HealthResponse:
    """Reports configuration, adapter file presence, and model load state."""
    return HealthResponse(
        status="ok",
        service="NEO AI Inference Service",
        base_model=settings.base_model_id,
        adapter_path=str(settings.adapter_path),
        adapter_exists=model_manager.adapter_files_present(),
        model_loaded=model_manager.is_loaded,
        device=model_manager.loaded_device,
    )


@app.post("/generate", response_model=GenerateResponse)
def generate_text(
    payload: GenerateRequest,
    x_api_key: Optional[str] = Header(default=None, alias="X-API-Key"),
) -> GenerateResponse:
    """Inference endpoint (validates X-API-Key when configured)."""
    _verify_api_key(x_api_key)

    if not model_manager.is_loaded:
        raise HTTPException(
            status_code=503,
            detail="Model is not loaded yet. Deploy and load on Kaggle GPU.",
        )

    messages = _build_messages(payload)
    result = model_manager.generate(
        messages=messages,
        max_new_tokens=payload.max_new_tokens,
        temperature=payload.temperature,
        top_p=payload.top_p,
    )

    return GenerateResponse(
        status="ok",
        model=f"{settings.base_model_id}+neo_multilingual_adapter",
        reply=result["reply"],
        response=result["reply"],
        prompt_tokens=result["prompt_tokens"],
        completion_tokens=result["completion_tokens"],
    )
