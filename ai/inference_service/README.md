# NEO AI Inference Service

FastAPI inference service designed to serve **`Qwen/Qwen3-1.7B`** paired with the LoRA adapter at `E:\NEO\ai\models\NEO_multilingual_adapter (2)`.

## Folder Structure

```text
inference_service/
├── app/
│   ├── __init__.py       # Package marker
│   ├── main.py           # FastAPI routes (/, /health, /generate)
│   ├── config.py         # Environment-based model & server settings
│   ├── model_loader.py   # Separated base model + PEFT LoRA loader
│   └── schemas.py        # Pydantic request/response models
├── requirements.txt      # Dependencies for Kaggle GPU / runtime deployment
├── .env.example          # Sample non-secret configuration
└── README.md             # Service overview
```

## Target Deployment

Because local laptop hardware uses CPU-only PyTorch with limited free RAM, actual model loading and GPU inference are intended to run on **Kaggle GPU** (with the PHP backend calling the deployed FastAPI URL).

## Step 2 Status

- Project structure and configuration files are initialized.
- Packages (`transformers`, `peft`, `accelerate`, `safetensors`) are **not** installed locally yet, and the base model is **not** downloaded or loaded on startup.
