"""Pydantic request and response schemas for the inference API."""

from __future__ import annotations

from typing import Literal, Optional

from pydantic import BaseModel, Field, model_validator


class HealthResponse(BaseModel):
    """Service readiness and model configuration status."""

    status: str
    service: str
    base_model: str
    adapter_path: str
    adapter_exists: bool
    model_loaded: bool
    device: str


class ChatMessageInput(BaseModel):
    """Single conversation turn passed to the model chat template."""

    role: Literal["system", "user", "assistant"]
    content: str = Field(..., min_length=1, max_length=16000)


class GenerateRequest(BaseModel):
    """Request payload for text or chat generation."""

    prompt: Optional[str] = Field(default=None, min_length=1, max_length=16000)
    history: list[ChatMessageInput] = Field(default_factory=list)
    messages: Optional[list[ChatMessageInput]] = None
    max_new_tokens: int = Field(default=256, ge=1, le=2048)
    temperature: float = Field(default=0.7, ge=0.0, le=2.0)
    top_p: float = Field(default=0.9, gt=0.0, le=1.0)

    @model_validator(mode="after")
    def validate_input_present(self) -> GenerateRequest:
        has_prompt = self.prompt is not None and self.prompt.strip() != ""
        has_messages = self.messages is not None and len(self.messages) > 0
        if not has_prompt and not has_messages:
            raise ValueError("Either 'prompt' or non-empty 'messages' must be provided.")
        return self


class GenerateResponse(BaseModel):
    """Structured response returned after model inference."""

    status: str
    model: str
    reply: str
    response: str
    prompt_tokens: int
    completion_tokens: int
