"""Separated model & LoRA adapter manager (no automatic downloads on import)."""

from __future__ import annotations

import re
from pathlib import Path
from typing import Any

from .config import InferenceSettings

MULTILINGUAL_SYSTEM_PROMPT = (
    "You are NEO AI, a helpful, concise, multilingual personal AI assistant "
    "who responds naturally in English, Tamil, and Tanglish."
)


class ModelManager:
    """Manages loading and inference for Qwen/Qwen3-1.7B + LoRA adapter.

    Actual weights are loaded explicitly on the target GPU runtime.
    """

    REQUIRED_ADAPTER_FILES = (
        "adapter_config.json",
        "adapter_model.safetensors",
        "tokenizer_config.json",
        "tokenizer.json",
    )

    def __init__(self, settings: InferenceSettings) -> None:
        self._settings = settings
        self._model: Any = None
        self._tokenizer: Any = None
        self._loaded_device: str = "unloaded"

    @property
    def settings(self) -> InferenceSettings:
        return self._settings

    @property
    def is_loaded(self) -> bool:
        return self._model is not None and self._tokenizer is not None

    @property
    def loaded_device(self) -> str:
        return self._loaded_device

    def adapter_files_present(self) -> bool:
        adapter_dir: Path = self._settings.adapter_path
        if not adapter_dir.is_dir():
            return False
        return all((adapter_dir / name).is_file() for name in self.REQUIRED_ADAPTER_FILES)

    def load_model(self) -> None:
        """Loads base model and LoRA adapter into memory on demand.

        Note: Because `adapter_config.json` leaves `base_model_name_or_path` null,
        `settings.base_model_id` (`Qwen/Qwen3-1.7B`) is supplied explicitly.
        """
        if self.is_loaded:
            return

        if not self.adapter_files_present():
            raise FileNotFoundError(
                f"Required LoRA adapter files not found in: {self._settings.adapter_path}"
            )

        import torch
        from peft import PeftModel
        from transformers import AutoModelForCausalLM, AutoTokenizer

        dtype: Any = "auto"
        if self._settings.torch_dtype == "float16":
            dtype = torch.float16
        elif self._settings.torch_dtype == "bfloat16":
            dtype = torch.bfloat16
        elif self._settings.torch_dtype == "float32":
            dtype = torch.float32

        tokenizer = AutoTokenizer.from_pretrained(
            str(self._settings.adapter_path),
            trust_remote_code=False,
        )
        base_model = AutoModelForCausalLM.from_pretrained(
            self._settings.base_model_id,
            torch_dtype=dtype,
            device_map=self._settings.device,
            trust_remote_code=False,
        )
        model = PeftModel.from_pretrained(
            base_model,
            str(self._settings.adapter_path),
        )
        model.eval()

        self._tokenizer = tokenizer
        self._model = model
        self._loaded_device = str(getattr(model, "device", self._settings.device))

    def generate(
        self,
        messages: list[dict[str, str]],
        max_new_tokens: int,
        temperature: float,
        top_p: float,
    ) -> dict[str, Any]:
        """Runs text generation with Qwen3 thinking mode disabled."""
        if not self.is_loaded:
            raise RuntimeError("Model is not loaded.")

        import torch

        try:
            prompt_text = self._tokenizer.apply_chat_template(
                messages,
                tokenize=False,
                add_generation_prompt=True,
                enable_thinking=False,
            )
        except TypeError:
            prompt_text = self._tokenizer.apply_chat_template(
                messages,
                tokenize=False,
                add_generation_prompt=True,
            )

        inputs = self._tokenizer(prompt_text, return_tensors="pt").to(self._model.device)
        prompt_tokens = int(inputs["input_ids"].shape[-1])

        do_sample = temperature > 0.0
        with torch.no_grad():
            outputs = self._model.generate(
                **inputs,
                max_new_tokens=max_new_tokens,
                do_sample=do_sample,
                temperature=temperature if do_sample else None,
                top_p=top_p if do_sample else None,
                pad_token_id=self._tokenizer.pad_token_id,
                eos_token_id=self._tokenizer.eos_token_id,
            )

        generated_ids = outputs[0][prompt_tokens:]
        raw_text = self._tokenizer.decode(
            generated_ids,
            skip_special_tokens=True,
        ).strip()
        clean_text = re.sub(r"<think>.*?</think>", "", raw_text, flags=re.DOTALL).strip()

        return {
            "reply": clean_text,
            "prompt_tokens": prompt_tokens,
            "completion_tokens": int(generated_ids.shape[-1]),
        }
