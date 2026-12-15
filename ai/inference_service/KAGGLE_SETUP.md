# NEO AI – Kaggle GPU Inference Setup Guide

This guide prepares a **Kaggle GPU (Tesla T4)** notebook to load and test **`Qwen/Qwen3-1.7B`** paired with your LoRA adapter (`E:\NEO\ai\models\NEO_multilingual_adapter (2)`), trained with **PEFT `0.21.2`**.

> **Important:**
> - **Do not** run model weights or these installations on your laptop (CPU-only, limited free RAM).
> - Run the cells below inside a **Kaggle Notebook** with **Accelerator: GPU T4 x2** (or **GPU T4**) and **Internet: On**.
> - No fake outputs are included here; inspect the actual responses produced when you run each cell in Kaggle.

---

## 1. Securely Transfer the Adapter from `E:\NEO` to Kaggle

### Step A: Verify Only Adapter Files Are Included
Confirm that `E:\NEO\ai\models\NEO_multilingual_adapter (2)` contains only model/tokenizer files and **no** `.env` files, API keys, or personal data:
- `adapter_config.json`
- `adapter_model.safetensors`
- `tokenizer_config.json`
- `tokenizer.json`
- `chat_template.jinja`
- `training_config.json` *(optional metadata)*
- `README.md` *(optional model card)*

### Step B: Create a Clean ZIP Archive on Windows
Run this command in Windows PowerShell when you are ready to package the folder:

```powershell
Compress-Archive -Path "E:\NEO\ai\models\NEO_multilingual_adapter (2)\*" -DestinationPath "E:\NEO\ai\neo_multilingual_adapter.zip" -Force
```

*(Delete the temporary `.zip` locally after uploading if you do not want it in `E:\NEO\ai`, or avoid committing `.zip` files to Git.)*

### Step C: Upload as a **Private** Kaggle Dataset
1. Sign in to **Kaggle** → **Datasets** → **New Dataset**.
2. Upload `neo_multilingual_adapter.zip` (Kaggle automatically extracts ZIP uploads into your dataset directory).
3. Name the dataset (for example, `neo-multilingual-adapter`) and set visibility to **Private** (recommended so your custom adapter stays private).
4. Create a new **Kaggle Notebook**:
   - **Settings → Accelerator:** Select **GPU T4 x2** (or **GPU P100 / T4**).
   - **Settings → Internet:** Turn **On** (required to download `Qwen/Qwen3-1.7B` from Hugging Face).
   - **Input → Add Input → Your Datasets:** Attach `neo-multilingual-adapter`.
5. If you ever use gated Hugging Face models or tunnel tokens later, store them in **Kaggle Add-ons → Secrets**—never paste tokens directly into notebook cells.

---

## 2. Kaggle Notebook Cells (Run Sequentially)

### Cell 1: Check GPU, CUDA, and Python Environment

```python
import sys
import subprocess
import torch

print("Python version:", sys.version)
print("PyTorch version:", torch.__version__)
print("CUDA available:", torch.cuda.is_available())

if not torch.cuda.is_available():
    raise RuntimeError(
        "CUDA GPU is not available. In Kaggle, open Notebook Settings -> Accelerator "
        "and select 'GPU T4 x2' (or another NVIDIA GPU), then restart the session."
    )

print("GPU device:", torch.cuda.get_device_name(0))
print("GPU count:", torch.cuda.device_count())
subprocess.run(["nvidia-smi"], check=False)
```

---

### Cell 2: Install Compatible Inference & FastAPI Packages

```python
# Pin PEFT >= 0.21.2 to match the version used during adapter training.
!pip install -q --upgrade "transformers>=4.51.0" "peft>=0.21.2" "accelerate>=1.0.0" "safetensors>=0.4.5" "fastapi>=0.115.0" "uvicorn>=0.30.0" "pydantic>=2.7.0"

import transformers
import peft
import accelerate
import safetensors
import fastapi

print("transformers:", transformers.__version__)
print("peft:", peft.__version__)
print("accelerate:", accelerate.__version__)
print("safetensors:", safetensors.__version__)
print("fastapi:", fastapi.__version__)
```

---

### Cell 3: Locate and Validate the Uploaded Adapter Files

```python
from pathlib import Path

REQUIRED_FILES = [
    "adapter_config.json",
    "adapter_model.safetensors",
    "tokenizer_config.json",
    "tokenizer.json",
    "chat_template.jinja",
]

# Update the dataset folder name below if you named your Kaggle dataset differently.
CANDIDATE_DIRS = [
    Path("/kaggle/input/neo-multilingual-adapter"),
    Path("/kaggle/input/neo-multilingual-adapter/NEO_multilingual_adapter (2)"),
    Path("/kaggle/working/neo_multilingual_adapter"),
]

ADAPTER_DIR = None
for candidate in CANDIDATE_DIRS:
    if candidate.is_dir() and (candidate / "adapter_config.json").is_file():
        ADAPTER_DIR = candidate
        break

# Fallback: search /kaggle/input recursively for adapter_config.json
if ADAPTER_DIR is None:
    matches = list(Path("/kaggle/input").rglob("adapter_config.json"))
    if matches:
        ADAPTER_DIR = matches[0].parent

if ADAPTER_DIR is None:
    raise FileNotFoundError(
        "Could not find adapter_config.json under /kaggle/input or /kaggle/working. "
        "Attach your private Kaggle dataset under 'Add Input' and re-run this cell."
    )

missing_files = [name for name in REQUIRED_FILES if not (ADAPTER_DIR / name).is_file()]
if missing_files:
    raise FileNotFoundError(
        f"Adapter directory '{ADAPTER_DIR}' is missing required files: {missing_files}"
    )

print("Verified ADAPTER_DIR:", ADAPTER_DIR)
for file_path in sorted(ADAPTER_DIR.iterdir()):
    print(f" - {file_path.name} ({file_path.stat().st_size} bytes)")
```

---

### Cell 4: Load Base Model (`Qwen/Qwen3-1.7B`) on Tesla T4 GPU

```python
import torch
from transformers import AutoModelForCausalLM, AutoTokenizer

BASE_MODEL_ID = "Qwen/Qwen3-1.7B"

try:
    if not torch.cuda.is_available():
        raise RuntimeError("CUDA GPU required before loading Qwen/Qwen3-1.7B.")

    tokenizer = AutoTokenizer.from_pretrained(
        str(ADAPTER_DIR),
        trust_remote_code=False,
    )

    # Tesla T4 supports float16 natively.
    base_model = AutoModelForCausalLM.from_pretrained(
        BASE_MODEL_ID,
        torch_dtype=torch.float16,
        device_map="auto",
        trust_remote_code=False,
    )
    print("Base model loaded successfully on:", base_model.device)

except torch.cuda.OutOfMemoryError as exc:
    raise RuntimeError(
        "GPU out of memory loading Qwen/Qwen3-1.7B. Restart the Kaggle session to clear VRAM "
        "or ensure no other large models are loaded."
    ) from exc
except OSError as exc:
    raise RuntimeError(
        f"Failed to download or open '{BASE_MODEL_ID}'. Check Kaggle Internet setting and model ID."
    ) from exc
except Exception as exc:
    raise RuntimeError(f"Unexpected error loading base model: {exc}") from exc
```

---

### Cell 5: Load the LoRA Adapter (`PEFT 0.21.2`)

```python
from peft import PeftModel

try:
    # Explicitly attach the LoRA adapter onto the loaded base_model because
    # adapter_config.json sets base_model_name_or_path to null.
    model = PeftModel.from_pretrained(
        base_model,
        str(ADAPTER_DIR),
    )
    model.eval()
    print("LoRA adapter loaded successfully.")
    model.print_trainable_parameters()

except FileNotFoundError as exc:
    raise FileNotFoundError(f"Adapter files missing in {ADAPTER_DIR}: {exc}") from exc
except Exception as exc:
    raise RuntimeError(
        f"Failed to load LoRA adapter from '{ADAPTER_DIR}'. "
        f"Verify peft>=0.21.2 is installed. Details: {exc}"
    ) from exc
```

---

### Cell 6: Chat Helper with Qwen3 Thinking Mode Disabled

`chat_template.jinja` inside `NEO_multilingual_adapter (2)` explicitly checks `enable_thinking is false` and inserts an empty `<think>\n\n</think>\n\n` prefix so Qwen3 responds directly without long reasoning blocks.

```python
import re
import torch

SYSTEM_PROMPT = (
    "You are NEO AI, a helpful, concise, multilingual personal AI assistant "
    "who responds naturally in English, Tamil, and Tanglish."
)

def generate_reply(
    user_message: str,
    max_new_tokens: int = 200,
    temperature: float = 0.7,
    top_p: float = 0.9,
) -> dict:
    if not user_message or not user_message.strip():
        raise ValueError("user_message cannot be empty.")

    messages = [
        {"role": "system", "content": SYSTEM_PROMPT},
        {"role": "user", "content": user_message.strip()},
    ]

    # Disable Qwen3 thinking mode for ordinary chat responses.
    prompt_text = tokenizer.apply_chat_template(
        messages,
        tokenize=False,
        add_generation_prompt=True,
        enable_thinking=False,
    )

    inputs = tokenizer(prompt_text, return_tensors="pt").to(model.device)
    prompt_tokens = int(inputs["input_ids"].shape[-1])
    do_sample = temperature > 0.0

    with torch.no_grad():
        outputs = model.generate(
            **inputs,
            max_new_tokens=max_new_tokens,
            do_sample=do_sample,
            temperature=temperature if do_sample else None,
            top_p=top_p if do_sample else None,
            pad_token_id=tokenizer.pad_token_id,
            eos_token_id=tokenizer.eos_token_id,
        )

    generated_ids = outputs[0][prompt_tokens:]
    raw_text = tokenizer.decode(generated_ids, skip_special_tokens=True).strip()

    # Defensive strip in case any <think> block is ever emitted.
    clean_text = re.sub(r"<think>.*?</think>", "", raw_text, flags=re.DOTALL).strip()

    return {
        "response": clean_text,
        "prompt_tokens": prompt_tokens,
        "completion_tokens": int(generated_ids.shape[-1]),
    }
```

---

### Cell 7: Test English, Tamil, and Tanglish Prompts

```python
test_prompts = [
    ("English", "Hello NEO, introduce yourself in two short sentences."),
    ("Tamil", "வணக்கம் NEO, இன்றைக்கு என் வேலைகளை திட்டமிட உதவ முடியுமா?"),
    ("Tanglish", "Hi NEO, inniku naa productivity improve panna 3 simple tips sollu."),
]

for language, prompt in test_prompts:
    print(f"\n=== {language} ===")
    print("Prompt:", prompt)
    try:
        result = generate_reply(prompt, max_new_tokens=160, temperature=0.6)
        print("Response:", result["response"])
        print(
            f"Tokens -> prompt: {result['prompt_tokens']}, "
            f"completion: {result['completion_tokens']}"
        )
    except Exception as exc:
        print(f"Error running {language} prompt:", exc)
```

---

### Cell 8: Run FastAPI Inference Server (`X-API-Key` Protected, Background Thread)

Add a Kaggle Secret named `NEO_API_KEY` under **Add-ons → Secrets** (or set `os.environ["NEO_API_KEY"]` in the session) so only your PHP backend can call `/generate`.

```python
import hmac
import os
import re
import threading
import time
import requests
import torch
import uvicorn
from fastapi import FastAPI, Header, HTTPException
from pydantic import BaseModel, Field

def load_neo_api_key() -> str:
    try:
        from kaggle_secrets import UserSecretsClient
        secret = UserSecretsClient().get_secret("NEO_API_KEY")
        if secret and secret.strip():
            return secret.strip()
    except Exception:
        pass
    return os.getenv("NEO_API_KEY", "").strip()

NEO_API_KEY = load_neo_api_key()
if not NEO_API_KEY:
    raise RuntimeError(
        "NEO_API_KEY is not set. Add 'NEO_API_KEY' in Kaggle Add-ons -> Secrets "
        "or set os.environ['NEO_API_KEY'] before starting the public tunnel."
    )

if "tokenizer" not in globals() or "model" not in globals() or tokenizer is None or model is None:
    raise RuntimeError(
        "Qwen3 model/tokenizer is not loaded in memory yet. "
        "Run the model-loading cells (Cells 1-6) before starting FastAPI."
    )

api = FastAPI(title="NEO AI Kaggle Inference Service")

class HistoryTurn(BaseModel):
    role: str
    content: str = Field(..., min_length=1, max_length=16000)

class GenerateRequest(BaseModel):
    prompt: str = Field(..., min_length=1, max_length=16000)
    history: list[HistoryTurn] = Field(default_factory=list)
    max_new_tokens: int = Field(default=256, ge=1, le=1024)
    temperature: float = Field(default=0.7, ge=0.0, le=2.0)

def generate_chat_reply(
    prompt: str,
    history: list[HistoryTurn],
    max_new_tokens: int,
    temperature: float,
) -> str:
    # Keep the last 6 conversation turns (up to 12 user/assistant messages).
    recent_turns = [
        {"role": turn.role, "content": turn.content.strip()}
        for turn in history[-12:]
        if turn.role in ("user", "assistant") and turn.content.strip()
    ]
    messages = [
        {"role": "system", "content": SYSTEM_PROMPT},
        *recent_turns,
        {"role": "user", "content": prompt.strip()},
    ]

    prompt_text = tokenizer.apply_chat_template(
        messages,
        tokenize=False,
        add_generation_prompt=True,
        enable_thinking=False,
    )
    inputs = tokenizer(prompt_text, return_tensors="pt").to(model.device)
    prompt_tokens = int(inputs["input_ids"].shape[-1])
    do_sample = temperature > 0.0

    with torch.no_grad():
        outputs = model.generate(
            **inputs,
            max_new_tokens=max_new_tokens,
            do_sample=do_sample,
            temperature=temperature if do_sample else None,
            top_p=0.9 if do_sample else None,
            pad_token_id=tokenizer.pad_token_id,
            eos_token_id=tokenizer.eos_token_id,
        )

    generated_ids = outputs[0][prompt_tokens:]
    raw_text = tokenizer.decode(generated_ids, skip_special_tokens=True).strip()
    return re.sub(r"<think>.*?</think>", "", raw_text, flags=re.DOTALL).strip()

@api.get("/health")
def health():
    return {
        "status": "ok",
        "base_model": BASE_MODEL_ID,
        "adapter_path": str(ADAPTER_DIR),
        "model_loaded": model is not None,
        "cuda": torch.cuda.is_available(),
    }

@api.post("/generate")
def generate(
    payload: GenerateRequest,
    x_api_key: str | None = Header(default=None, alias="X-API-Key"),
):
    if not x_api_key or not hmac.compare_digest(x_api_key, NEO_API_KEY):
        raise HTTPException(status_code=401, detail="Invalid or missing X-API-Key")

    try:
        reply = generate_chat_reply(
            prompt=payload.prompt,
            history=payload.history,
            max_new_tokens=payload.max_new_tokens,
            temperature=payload.temperature,
        )
        return {"reply": reply}
    except Exception as exc:
        raise HTTPException(status_code=500, detail=str(exc))

config = uvicorn.Config(api, host="0.0.0.0", port=8000, log_level="warning")
server = uvicorn.Server(config)
thread = threading.Thread(target=server.run, daemon=True)
thread.start()
time.sleep(2)

health_resp = requests.get("http://127.0.0.1:8000/health", timeout=10)
print("GET /health ->", health_resp.status_code, health_resp.json())

gen_resp = requests.post(
    "http://127.0.0.1:8000/generate",
    headers={"X-API-Key": NEO_API_KEY},
    json={
        "prompt": "Hi NEO, give me one morning productivity tip.",
        "history": [],
        "max_new_tokens": 120,
        "temperature": 0.7,
    },
    timeout=60,
)
print("POST /generate ->", gen_resp.status_code, gen_resp.json())
```

---

### Cell 9: Launch `cloudflared` Quick Tunnel & Print Public HTTPS URL

```python
import re
import subprocess
import time

# Download cloudflared binary in Kaggle if not already present.
subprocess.run(
    [
        "bash",
        "-c",
        "if ! command -v cloudflared >/dev/null 2>&1; then "
        "wget -q -O /usr/local/bin/cloudflared "
        "https://github.com/cloudflare/cloudflared/releases/latest/download/cloudflared-linux-amd64 "
        "&& chmod +x /usr/local/bin/cloudflared; fi",
    ],
    check=True,
)

tunnel_log = "/tmp/cloudflared.log"
tunnel_proc = subprocess.Popen(
    ["cloudflared", "tunnel", "--url", "http://127.0.0.1:8000", "--no-autoupdate"],
    stdout=open(tunnel_log, "w"),
    stderr=subprocess.STDOUT,
)

public_url = None
for _ in range(30):
    time.sleep(1)
    with open(tunnel_log, "r", encoding="utf-8", errors="ignore") as f:
        match = re.search(r"https://[a-z0-9-]+\.trycloudflare\.com", f.read())
        if match:
            public_url = match.group(0)
            break

if not public_url:
    raise RuntimeError("Timed out waiting for trycloudflare.com URL. Check /tmp/cloudflared.log.")

print("Public Kaggle Inference URL:", public_url)
print("Paste this into E:\\NEO\\backend\\.env as AI_SERVICE_URL=" + public_url)
```

---

## 3. Troubleshooting Common Kaggle Errors

| Error | Cause | Fix |
|---|---|---|
| `RuntimeError: CUDA GPU is not available` | Kaggle Accelerator set to CPU | Open **Settings → Accelerator → GPU T4 x2** and restart |
| `FileNotFoundError: adapter_config.json` | Dataset not attached or folder nested | Check **Add Input** and run Cell 3's recursive search |
| `OSError` downloading `Qwen/Qwen3-1.7B` | Kaggle Internet disabled | Enable **Internet: On** in Kaggle Notebook Settings |
| `CUDA out of memory` | Existing tensors or large context | Restart session, keep `torch.float16` and `max_new_tokens <= 512` |
| Replies contain `<think>...</think>` | `enable_thinking=False` omitted | Ensure `enable_thinking=False` is passed to `apply_chat_template` |
| `HTTP 500: name 'tokenizer' is not defined` | FastAPI cell ran before model-loading cells | Run **Run All** / run the model + tokenizer loading cells first (and keep `tokenizer`/`model` global) |
