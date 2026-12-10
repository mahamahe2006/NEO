"""Configuration settings for the NEO AI FastAPI inference service."""

from __future__ import annotations

import os
from dataclasses import dataclass
from pathlib import Path

try:
    from dotenv import load_dotenv
except ImportError:  # python-dotenv is optional until dependencies are installed
    load_dotenv = None

SERVICE_ROOT = Path(__file__).resolve().parent.parent
DEFAULT_ADAPTER_DIR = (
    SERVICE_ROOT.parent / "models" / "NEO_multilingual_adapter (2)"
)

if load_dotenv is not None:
    load_dotenv(SERVICE_ROOT / ".env", override=False)


def _parse_int(value: str, fallback: int) -> int:
    try:
        return int(value)
    except ValueError:
        return fallback


def _parse_float(value: str, fallback: float) -> float:
    try:
        return float(value)
    except ValueError:
        return fallback


@dataclass(frozen=True)
class InferenceSettings:
    """Runtime settings loaded from environment variables."""

    host: str
    port: int
    base_model_id: str
    adapter_path: Path
    device: str
    torch_dtype: str
    max_new_tokens: int
    temperature: float
    inference_api_key: str

    @classmethod
    def from_env(cls) -> InferenceSettings:
        raw_adapter = os.getenv("ADAPTER_PATH", "").strip()
        if raw_adapter:
            candidate = Path(raw_adapter)
            adapter_path = (
                candidate if candidate.is_absolute() else (SERVICE_ROOT / candidate).resolve()
            )
        else:
            adapter_path = DEFAULT_ADAPTER_DIR

        api_key = (
            os.getenv("INFERENCE_API_KEY", "").strip()
            or os.getenv("NEO_API_KEY", "").strip()
        )

        return cls(
            host=os.getenv("HOST", "0.0.0.0").strip() or "0.0.0.0",
            port=_parse_int(os.getenv("PORT", "8000"), 8000),
            base_model_id=os.getenv("BASE_MODEL_ID", "Qwen/Qwen3-1.7B").strip()
            or "Qwen/Qwen3-1.7B",
            adapter_path=adapter_path,
            device=os.getenv("DEVICE", "auto").strip() or "auto",
            torch_dtype=os.getenv("TORCH_DTYPE", "auto").strip() or "auto",
            max_new_tokens=_parse_int(os.getenv("MAX_NEW_TOKENS", "256"), 256),
            temperature=_parse_float(os.getenv("TEMPERATURE", "0.7"), 0.7),
            inference_api_key=api_key,
        )
