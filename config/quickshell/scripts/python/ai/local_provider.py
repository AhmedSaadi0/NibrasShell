import sys
from typing import Any, Dict, List, Optional, Tuple

import requests
from base_provider import LLMProvider


class LocalProvider(LLMProvider):
    def __init__(
        self,
        api_key,
        model,
        base_url=None,
        system_instruction=None,
        temperature=0.7,
        json_mode=False,
        timeout=600,
    ):
        super().__init__(
            api_key,
            model,
            system_instruction,
            temperature,
            json_mode,
            timeout,
        )
        self.base_url = base_url or "http://127.0.0.1:8080"

    def generate(
        self, message: str, history: Optional[List[Dict[str, str]]] = None
    ) -> Tuple[str, Dict[str, Any]]:
        history = history or []
        messages: List[Dict[str, str]] = []

        if self.system_instruction:
            messages.append(
                {"role": "system", "content": self.system_instruction}
            )

        for h in history:
            messages.append(
                {
                    "role": h.get("role", "user"),
                    "content": h.get("content", ""),
                }
            )

        messages.append({"role": "user", "content": str(message)})

        timeout_s = getattr(self, "timeout", 600)
        payload = {
            "model": getattr(self, "model", "local-model"),
            "messages": messages,
            "temperature": getattr(self, "temperature", 0.7),
            # إلغاء مرحلة thinking في المودل المحلي (Strata / llama.cpp)
            # حتى لا تُهدر آلاف التوكنات قبل إنتاج JSON المطلوب.
            "chat_template_kwargs": {"enable_thinking": False},
            # "top_p": 0.9,
            # "max_tokens": 4096,
            "stream": False,
        }
        if getattr(self, "json_mode", False):
            payload["response_format"] = {"type": "json_object"}

        base_url = getattr(self, "base_url", "http://127.0.0.1:8080")
        endpoint = f"{base_url.rstrip('/')}/v1/chat/completions"

        headers = {
            "Content-Type": "application/json",
            "Authorization": f"Bearer {getattr(self, 'api_key', 'sk-local')}",
        }

        try:
            response = requests.post(
                endpoint,
                headers=headers,
                json=payload,
                timeout=(10, timeout_s),
            )
            response.raise_for_status()
            data = response.json()

            text = data["choices"][0]["message"]["content"].strip()
            return text, {}

        except requests.exceptions.Timeout as e:
            raise TimeoutError(
                f"AI request timed out after {timeout_s}s"
            ) from e

        except requests.exceptions.ConnectionError as e:
            print(
                f"[Local LLM Error] Connection failed: {endpoint}",
                file=sys.stderr,
            )
            raise ConnectionError(
                f"Connection failed: {endpoint} ({e})"
            ) from e

        except requests.exceptions.HTTPError as e:
            print(f"[Local LLM Error] HTTP Error: {e}", file=sys.stderr)
            raise RuntimeError(f"HTTP Error: {e}") from e

        except Exception as e:
            print(f"[Local LLM Error] {e}", file=sys.stderr)
            raise RuntimeError(str(e)) from e
