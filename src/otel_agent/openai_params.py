"""Chat Completions compatibility for the official OpenAI upstream."""
import re
from urllib.parse import urlsplit

from otel_agent.config import Provider


def apply_chat_param_compat(provider: Provider, body: dict) -> dict:
    """Apply after translation, using the upstream model id, not the routing prefix."""
    if (
        "max_tokens" not in body
        or provider.api_format != "openai"
        or urlsplit(provider.base_url).hostname != "api.openai.com"
        or not re.match(r"^gpt-5(?:\.\d+)?(?:-|$)", body["model"])
    ):
        return body

    # GPT-5 rejects the old key even when the new one is also present.
    out = body.copy()
    legacy_limit = out.pop("max_tokens")
    out.setdefault("max_completion_tokens", legacy_limit)
    return out
