from base_provider import LLMProvider
from openai import OpenAI


_FORMAT_MARKERS = ("response_format", "json_object", "structured", "unsupported format")


def _is_response_format_unsupported(exc: Exception) -> bool:
    """True only for a 400 / explicit unsupported-format rejection.

    Requires BOTH a 400 status (or an explicit "unsupported format" phrase)
    AND a format-related marker in the error text, so unrelated 400s
    (bad model name, invalid message, context length, ...) are never retried.
    Never retry on timeouts, 429 rate limits, or 5xx errors.
    """
    text = str(exc).lower()
    if not any(marker in text for marker in _FORMAT_MARKERS):
        return False
    status = getattr(exc, "status_code", None)
    if status == 400:
        return True
    return "unsupported format" in text


class OpenRouterProvider(LLMProvider):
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
        # OpenRouter يستخدم هذا الرابط افتراضياً ويمكن تجاوزه عبر aiBaseUrl
        self.base_url = base_url or "https://openrouter.ai/api/v1"
        super().__init__(
            api_key,
            model,
            system_instruction,
            temperature,
            json_mode,
            timeout,
        )

    def generate(self, message, history):
        # تعريف العميل مع رابط OpenRouter
        client = OpenAI(
            api_key=self.api_key,
            base_url=self.base_url,
            timeout=self.timeout,
            max_retries=0,
        )

        messages = []
        # إضافة تعليمات النظام إن وجدت
        if self.system_instruction:
            messages.append(
                {"role": "system", "content": self.system_instruction}
            )

        # إضافة التاريخ (History)
        messages.extend(history)

        # إضافة رسالة المستخدم الحالية
        messages.append({"role": "user", "content": message})

        # إعداد وضع JSON إن وجد
        # ملاحظة: ليس كل النماذج في OpenRouter تدعم json_object
        resp_format = {"type": "json_object"} if self.json_mode else None

        try:
            response = client.chat.completions.create(
                model=self.model,
                messages=messages,
                temperature=self.temperature,
                response_format=resp_format,
            )
        except Exception as exc:
            if resp_format is None or not _is_response_format_unsupported(exc):
                raise
            response = client.chat.completions.create(
                model=self.model,
                messages=messages,
                temperature=self.temperature,
                response_format=None,
            )

        return response.choices[0].message.content, {}
