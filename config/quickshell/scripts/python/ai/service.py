"""Persistent AI backend service (JSONL over stdin/stdout).

The QML frontend owns the request queue (priority/cooldown/throttle) and sends
one request at a time as a JSON line. This service receives the request, waits
for the model (with the configured timeout enforced by the providers), returns
the result envelope and manages conversation history. Failure details are
returned in the response envelope for the current session only (no persistent
log).

Protocol:
  stdin  : {"id": "...", "preset": "...", "message": "...", "message_key": null, "message_vars": {}}
  stdout : {"id": "...", "success": true,  "response": {...}, "error": ""}
           {"id": "...", "success": false, "response": null, "error": "...", "details": {...}}
"""

from __future__ import annotations

import argparse
import contextlib
import hashlib
import json
import re
import sys
import time
from collections.abc import Callable
from datetime import datetime
from pathlib import Path
from typing import Any

import main as ai_main

from config import REQUEST_TIMEOUT_S, resolve_preset_request

_parent_dir = str(Path(__file__).resolve().parent.parent)
if _parent_dir not in sys.path:
    sys.path.append(_parent_dir)
import xdg_paths  # noqa: E402

_HTTP_STATUS_RE = re.compile(r"\b(?:401|403|408|429|5\d{2})\b")
_MAX_ERROR_LEN = 2000


def _now_iso() -> str:
    return datetime.now().astimezone().isoformat(timespec="seconds")


def classify_error(message: str) -> str:
    text = (message or "").lower()
    if any(k in text for k in ("timed out", "timeout", "deadline")):
        return "timeout"
    if any(
        k in text for k in ("connection", "connect", "network", "unreachable")
    ):
        return "connection"
    if _HTTP_STATUS_RE.search(text) or any(
        k in text for k in ("rate limit", "http error", "status code")
    ):
        return "http"
    if "json" in text:
        return "json"
    return "provider"


def _sanitize_error(message: Any, secrets: list | None = None) -> str:
    text = str(message or "").strip()
    for secret in secrets or []:
        if secret and isinstance(secret, str) and len(secret) >= 4:
            text = text.replace(secret, "***")
    if len(text) > _MAX_ERROR_LEN:
        text = text[:_MAX_ERROR_LEN] + "... [truncated]"
    return text


class AiService:
    def __init__(
        self,
        config_path: str | None = None,
        executor: Callable[[dict[str, Any]], dict[str, Any]] | None = None,
        timeout_s: int = REQUEST_TIMEOUT_S,
    ):
        self.config_path = config_path
        self.executor = executor or ai_main.execute_request
        try:
            timeout_s = int(timeout_s)
        except (TypeError, ValueError):
            timeout_s = REQUEST_TIMEOUT_S
        self.timeout_s = timeout_s if timeout_s > 0 else REQUEST_TIMEOUT_S
        self.histories: dict[str, list] = {}
        self._history_persona: dict[str, str] = {}
        self._cached_config: dict | None = None
        self._config_stat: tuple | None = None

    def _load_app_config(self) -> dict:
        if not self.config_path:
            return {}
        try:
            path = Path(self.config_path)
            if not path.exists():
                self._cached_config = None
                self._config_stat = None
                return {}
            stat = path.stat()
            stat_key = (stat.st_mtime_ns, stat.st_size)
            if self._cached_config is not None and stat_key == self._config_stat:
                return self._cached_config
            data = json.loads(path.read_text(encoding="utf-8"))
            if not isinstance(data, dict):
                data = {}
            self._cached_config = data
            self._config_stat = stat_key
            return data
        except FileNotFoundError:
            self._cached_config = None
            self._config_stat = None
            return {}
        except Exception as e:
            print(
                f"[AiBackend] Failed to read config '{self.config_path}': {e}",
                file=sys.stderr,
                flush=True,
            )
            return self._cached_config or {}

    def _build_details(
        self,
        req_id: Any,
        preset: Any,
        resolved: dict[str, Any],
        error_message: str,
        elapsed_ms: int,
    ) -> dict[str, Any]:
        persona = (resolved.get("user_persona") or "").strip()
        persona_sha8 = (
            hashlib.sha256(persona.encode("utf-8")).hexdigest()[:8]
            if persona
            else "-"
        )
        return {
            "timestamp": _now_iso(),
            "request_id": str(req_id) if req_id is not None else "unknown",
            "preset": str(preset or ""),
            "provider": resolved.get("provider", ""),
            "model": resolved.get("model", ""),
            "persona_len": len(persona),
            "persona_sha8": persona_sha8,
            "error_type": classify_error(error_message),
            "error": error_message,
            "elapsed_ms": elapsed_ms,
            "timeout_s": self.timeout_s,
        }

    def handle_request(self, req: dict[str, Any]) -> dict[str, Any]:
        start = time.monotonic()
        raw_id = req.get("id")
        req_id = raw_id if raw_id is not None else "default"
        preset = req.get("preset")
        resolved: dict[str, Any] = {}
        history_key = None
        history_turns = None

        try:
            if not preset:
                raise ValueError("Missing preset")
            app_config = self._load_app_config()
            resolved = resolve_preset_request(str(preset), app_config)

            message_vars = req.get("message_vars")
            if message_vars is None:
                message_vars = {}
            elif not isinstance(message_vars, dict):
                raise ValueError("message_vars must be a JSON object")

            history_key = resolved.get("history_key")
            history_turns = resolved.get("history_turns")
            history = []
            history_reset = False
            persona_key = (resolved.get("user_persona") or "").strip()
            if history_key and history_turns:
                previous_persona = self._history_persona.get(history_key)
                if (
                    previous_persona is not None
                    and previous_persona != persona_key
                ):
                    self.histories[history_key] = []
                    history_reset = True
                self._history_persona[history_key] = persona_key
                history = list(self.histories.get(history_key, []))
            print(
                "[AiDiag] preset={} history_key={} history_len={} "
                "history_reset={} history_turns={}".format(
                    preset,
                    history_key or "-",
                    len(history),
                    history_reset,
                    history_turns,
                ),
                file=sys.stderr,
                flush=True,
            )

            request = {
                "preset": str(preset),
                "message": req.get("message"),
                "message_key": req.get("message_key"),
                "message_vars": message_vars,
                "provider": resolved["provider"],
                "api_key": resolved["api_key"],
                "model": resolved["model"],
                "base_url": resolved.get("base_url"),
                "preferred_language": resolved["preferred_language"],
                "user_persona": resolved.get("user_persona"),
                "history": history,
                "json_mode": bool(resolved.get("json_mode")),
                "timeout_s": self.timeout_s,
            }

            # عزل أي print عرضي داخل المزوّدين/المكتبات عن قناة stdout (JSONL)
            with contextlib.redirect_stdout(sys.stderr):
                output = self.executor(request)

            if not isinstance(output, dict):
                raise RuntimeError("Executor returned an invalid response payload")

            if output.get("success") is True and output.get("response") is not None:
                if history_key and history_turns is not None:
                    updated = output.get("updated_history") or []
                    max_messages = max(0, int(history_turns) * 2)
                    if max_messages == 0:
                        updated = []
                    elif len(updated) > max_messages:
                        updated = updated[-max_messages:]
                    self.histories[history_key] = list(updated)

                return {
                    "id": req_id,
                    "success": True,
                    "response": output.get("response"),
                    "error": "",
                }

            raise RuntimeError(output.get("error") or "Empty AI response")

        except Exception as e:
            raw_error = str(e) or e.__class__.__name__
            error_message = _sanitize_error(
                raw_error, secrets=[resolved.get("api_key")]
            )
            elapsed_ms = int((time.monotonic() - start) * 1000)
            details = self._build_details(
                req_id, preset, resolved, error_message, elapsed_ms
            )
            return {
                "id": req_id,
                "success": False,
                "response": None,
                "error": error_message,
                "details": details,
            }

    def run(self, stdin=None, stdout=None) -> None:
        stdin = stdin if stdin is not None else sys.stdin
        stdout = stdout if stdout is not None else sys.stdout

        for raw_line in stdin:
            line = raw_line.strip()
            if not line:
                continue

            try:
                req = json.loads(line)
                if not isinstance(req, dict):
                    raise ValueError("Request must be a JSON object")
            except Exception as e:
                error_message = _sanitize_error(f"Invalid request: {e}")
                details = self._build_details(
                    None, None, {}, error_message, 0
                )
                response = {
                    "id": None,
                    "success": False,
                    "response": None,
                    "error": error_message,
                    "details": details,
                }
            else:
                response = self.handle_request(req)

            if not _emit(stdout, response, self.timeout_s):
                break


def _emit(stdout, payload: dict[str, Any], timeout_s: int) -> bool:
    """Write one JSONL response line. Returns False on broken pipe."""
    try:
        serialized = json.dumps(payload, ensure_ascii=False)
    except (TypeError, ValueError) as e:
        error_message = _sanitize_error(f"Failed to serialize response: {e}")
        source_details = payload.get("details") if isinstance(payload, dict) else None
        if not isinstance(source_details, dict):
            source_details = {}
        fallback = {
            "id": payload.get("id") if isinstance(payload, dict) else None,
            "success": False,
            "response": None,
            "error": error_message,
            "details": {
                "timestamp": _now_iso(),
                "request_id": (
                    str(payload.get("id"))
                    if isinstance(payload, dict)
                    and payload.get("id") is not None
                    else "unknown"
                ),
                "preset": str(source_details.get("preset", "")),
                "provider": str(source_details.get("provider", "")),
                "model": str(source_details.get("model", "")),
                "error_type": "json",
                "error": error_message,
                "elapsed_ms": 0,
                "timeout_s": timeout_s,
            },
        }
        try:
            serialized = json.dumps(fallback, ensure_ascii=False)
        except (TypeError, ValueError):
            serialized = json.dumps(
                {
                    "id": None,
                    "success": False,
                    "response": None,
                    "error": error_message,
                    "details": {
                        "timestamp": _now_iso(),
                        "request_id": "unknown",
                        "preset": "",
                        "provider": "",
                        "model": "",
                        "error_type": "json",
                        "error": error_message,
                        "elapsed_ms": 0,
                        "timeout_s": timeout_s,
                    },
                },
                ensure_ascii=False,
            )

    try:
        stdout.write(serialized + "\n")
        stdout.flush()
        return True
    except BrokenPipeError:
        return False


def main(argv=None) -> None:
    parser = argparse.ArgumentParser(description="Nibras AI backend service")
    parser.add_argument(
        "--config",
        default=str(
            xdg_paths.xdg_config_home() / "nibrasshell" / "config.json"
        ),
    )
    parser.add_argument("--timeout", type=int, default=REQUEST_TIMEOUT_S)
    args = parser.parse_args(argv)

    service = AiService(
        config_path=args.config,
        timeout_s=args.timeout,
    )
    print(
        f"[AiBackend] Service ready (timeout={service.timeout_s}s)",
        file=sys.stderr,
        flush=True,
    )
    service.run()


if __name__ == "__main__":
    main()
