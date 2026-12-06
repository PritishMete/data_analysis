"""Server-side NVIDIA NIM chat completions for InsightFlow agents."""
import os


def _settings():
    key = os.getenv("NVIDIA_API_KEY")
    model = os.getenv("NVIDIA_MODEL")
    if not key or not model:
        raise RuntimeError("Configure NVIDIA_API_KEY and NVIDIA_MODEL on the backend.")
    base = os.getenv("NVIDIA_BASE_URL", "https://integrate.api.nvidia.com/v1")
    return key, model, base.rstrip("/")


def agent_model():
    from google.adk.models.lite_llm import LiteLlm

    key, model, base = _settings()
    return LiteLlm(model=f"openai/{model}", api_base=base, api_key=key)


async def complete(prompt: str) -> str:
    from openai import AsyncOpenAI

    key, model, base = _settings()
    async with AsyncOpenAI(api_key=key, base_url=base, timeout=60) as client:
        response = await client.chat.completions.create(
            model=model, messages=[{"role": "user", "content": prompt}], temperature=0,
        )
    return response.choices[0].message.content or ""
