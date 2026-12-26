import contextlib
import io
import json
import sys
from pathlib import Path
from unittest import mock

import pytest

AI_DIR = Path(__file__).resolve().parents[1] / "scripts" / "python" / "ai"
if str(AI_DIR) not in sys.path:
    sys.path.insert(0, str(AI_DIR))

import local_provider  # noqa: E402
import main as ai_main  # noqa: E402
import service  # noqa: E402

import config  # noqa: E402


def _write_config(tmp_path: Path, data: dict) -> str:
    path = tmp_path / "config.json"
    path.write_text(json.dumps(data, ensure_ascii=False), encoding="utf-8")
    return str(path)


def _base_config() -> dict:
    return {
        "aiProvider": "local",
        "aiApiKey": "main-key",
        "aiPreferredLanguage": "Arabic",
        "weatherAiApiKey": "",
        "weatherAiModel": "weather-model",
        "weatherPersona": "weather-persona",
        "weatherAiHistoryTurns": 2,
        "musicAiApiKey": "music-key",
        "musicAiModel": "music-model",
        "musicPersona": "music-persona",
        "musicAiHistoryTurns": 1,
        "systemAiApiKey": "system-key",
        "systemAiModel": "system-model",
        "systemPersona": "system-persona",
        "systemReactionPersona": "reaction-persona",
        "todoPersona": "todo-persona",
    }


def test_resolve_preset_request_maps_config_fields():
    cfg = _base_config()

    weather = config.resolve_preset_request("weather", cfg)
    assert weather["provider"] == "local"
    assert weather["api_key"] == "main-key"  # fallback to aiApiKey
    assert weather["model"] == "weather-model"
    assert weather["user_persona"] == "weather-persona"
    assert weather["history_turns"] == 2
    assert weather["history_key"] == "weather"

    music = config.resolve_preset_request("music", cfg)
    assert music["api_key"] == "music-key"
    assert music["history_turns"] == 1

    system_action = config.resolve_preset_request("system_action", cfg)
    assert system_action["api_key"] == "system-key"
    assert system_action["model"] == "system-model"
    assert system_action["user_persona"] == "reaction-persona"
    assert system_action["history_key"] is None

    todo = config.resolve_preset_request("todo", cfg)
    assert todo["user_persona"] == "todo-persona"
    assert todo["preferred_language"] == "Arabic"

    idle = config.resolve_preset_request("idle_capsule", cfg)
    assert idle["user_persona"] == "system-persona"


def test_resolve_preset_request_unknown_preset_raises():
    with pytest.raises(ValueError):
        config.resolve_preset_request("nope", {})


def test_ai_service_resolves_config_and_returns_success(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    captured = {}

    def fake_executor(req):
        captured.update(req)
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": [
                {"role": "user", "content": "q"},
                {"role": "assistant", "content": "a"},
            ],
            "error": "",
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    response = svc.handle_request(
        {
            "id": "SystemActions",
            "preset": "system_action",
            "message": "Generate system action responses",
        }
    )

    assert response == {
        "id": "SystemActions",
        "success": True,
        "response": {"ok": True},
        "error": "",
    }
    assert captured["provider"] == "local"
    assert captured["api_key"] == "system-key"
    assert captured["model"] == "system-model"
    assert captured["user_persona"] == "reaction-persona"
    assert captured["preferred_language"] == "Arabic"
    assert captured["json_mode"] is True


def test_ai_service_timeout_returns_details(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())

    def fake_executor(_req):
        return {
            "success": False,
            "response": None,
            "error": "AI request timed out after 600s",
            "updated_history": [],
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    response = svc.handle_request(
        {"id": "SystemActions", "preset": "system_action", "message": "x"}
    )

    assert response["id"] == "SystemActions"
    assert response["success"] is False
    assert response["error"] == "AI request timed out after 600s"
    details = response["details"]
    assert details["error_type"] == "timeout"
    assert details["preset"] == "system_action"
    assert details["provider"] == "local"
    assert details["model"] == "system-model"
    assert details["timeout_s"] == 600
    assert "elapsed_ms" in details
    assert details["timestamp"]
    assert details["request_id"] == "SystemActions"


def test_ai_service_classifies_errors():
    assert service.classify_error("AI request timed out after 600s") == "timeout"
    assert service.classify_error("Connection failed: http://127.0.0.1:8080") == "connection"
    assert service.classify_error("HTTP Error: 500 Server Error") == "http"
    assert service.classify_error("HTTP 429 rate limit") == "http"
    assert service.classify_error("retried after 5 seconds") == "provider"
    assert service.classify_error("JSON parsing failed: ...") == "json"
    assert service.classify_error("Ollama Error: unknown") == "provider"



def test_history_is_kept_and_capped_per_preset(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    seen_history = []

    def fake_executor(req):
        seen_history.append(list(req["history"]))
        history = list(req["history"])
        history.append({"role": "user", "content": "u"})
        history.append({"role": "assistant", "content": "a"})
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": history,
            "error": "",
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    for _ in range(3):
        svc.handle_request(
            {"id": "WeatherService", "preset": "weather", "message": "m"}
        )

    # weatherAiHistoryTurns=2 -> max 4 messages
    assert seen_history[0] == []
    assert len(seen_history[1]) == 2
    assert len(seen_history[2]) == 4
    assert len(svc.histories["weather"]) == 4


def test_history_resets_when_persona_changes(tmp_path):
    cfg = _base_config()
    cfg_path = _write_config(tmp_path, cfg)
    seen_history = []
    reset_flags = []

    def fake_executor(req):
        seen_history.append(list(req["history"]))
        history = list(req["history"])
        history.append({"role": "user", "content": "u"})
        history.append({"role": "assistant", "content": "a"})
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": history,
            "error": "",
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)

    def run():
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            svc.handle_request(
                {"id": "WeatherService", "preset": "weather", "message": "m"}
            )
        out = stderr.getvalue()
        reset_flags.append("history_reset=True" in out)
        return out

    run()
    run()
    assert reset_flags == [False, False]
    assert len(seen_history[0]) == 0
    assert len(seen_history[1]) == 2

    # Change the persona in the config (same service instance, no restart).
    cfg["weatherPersona"] = "a totally different sharp-tongued persona"
    _write_config(tmp_path, cfg)
    run()
    assert reset_flags[-1] is True
    assert seen_history[2] == []

    # Same persona again -> history continues from the reset point.
    run()
    assert reset_flags[-1] is False
    assert len(seen_history[3]) == 2


def test_history_disabled_when_turns_zero(tmp_path):
    cfg = _base_config()
    cfg["weatherAiHistoryTurns"] = 0
    cfg_path = _write_config(tmp_path, cfg)
    seen_history = []

    def fake_executor(req):
        seen_history.append(list(req["history"]))
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": [{"role": "user", "content": "u"}],
            "error": "",
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    svc.handle_request({"id": "WeatherService", "preset": "weather", "message": "m"})
    svc.handle_request({"id": "WeatherService", "preset": "weather", "message": "m"})
    assert seen_history == [[], []]
    assert svc.histories.get("weather", []) == []


def test_service_run_jsonl_protocol(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())

    def fake_executor(req):
        if req["preset"] == "weather":
            return {
                "success": True,
                "response": {"ok": True},
                "updated_history": [],
                "error": "",
            }
        return {"success": False, "error": "boom"}

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    stdin = io.StringIO(
        json.dumps({"id": "w", "preset": "weather", "message": "hi"}) + "\n"
        + "not json\n"
        + json.dumps({"id": "s", "preset": "system_action", "message": "x"}) + "\n"
    )
    stdout = io.StringIO()
    svc.run(stdin=stdin, stdout=stdout)

    responses = [json.loads(line) for line in stdout.getvalue().splitlines()]
    assert responses[0]["id"] == "w"
    assert responses[0]["success"] is True
    assert responses[1]["success"] is False
    assert "Invalid request" in responses[1]["error"]
    assert responses[2]["id"] == "s"
    assert responses[2]["success"] is False
    assert responses[2]["error"] == "boom"


def test_local_provider_disables_thinking_and_sets_timeout():
    fake_response = mock.MagicMock()
    fake_response.json.return_value = {
        "choices": [{"message": {"content": '{"ok": true}'}}]
    }

    with mock.patch.object(
        local_provider.requests, "post", return_value=fake_response
    ) as post:
        provider = local_provider.LocalProvider(
            api_key="k",
            model="m",
            system_instruction="sys",
            temperature=0.2,
            json_mode=True,
            timeout=600,
        )
        text, _ = provider.generate("hello", [])

    assert text == '{"ok": true}'
    _, kwargs = post.call_args
    assert kwargs["json"]["chat_template_kwargs"] == {"enable_thinking": False}
    assert kwargs["timeout"] == (10, 600)
    assert kwargs["json"]["stream"] is False
    fake_response.raise_for_status.assert_called_once()


def test_local_provider_raises_timeout_error():
    provider = local_provider.LocalProvider(
        api_key="k", model="m", timeout=600
    )
    with mock.patch.object(
        local_provider.requests,
        "post",
        side_effect=local_provider.requests.exceptions.Timeout(),
    ):
        with pytest.raises(TimeoutError, match="timed out after 600s"):
            provider.generate("hello", [])


def test_local_provider_raises_connection_error():
    provider = local_provider.LocalProvider(
        api_key="k", model="m", timeout=600
    )
    with mock.patch.object(
        local_provider.requests,
        "post",
        side_effect=local_provider.requests.exceptions.ConnectionError(
            "refused"
        ),
    ):
        with pytest.raises(ConnectionError, match="Connection failed"):
            provider.generate("hello", [])


def test_service_passes_timeout_s_to_executor_and_details(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    captured = {}

    def fake_executor(req):
        captured.update(req)
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": [],
            "error": "",
        }

    svc = service.AiService(
        config_path=cfg_path, executor=fake_executor, timeout_s=123
    )
    ok = svc.handle_request(
        {"id": "x", "preset": "system_action", "message": "m"}
    )
    assert ok["success"] is True
    assert captured["timeout_s"] == 123

    failing = service.AiService(
        config_path=cfg_path,
        executor=lambda _req: {"success": False, "error": "timeout"},
        timeout_s=321,
    )
    failed = failing.handle_request(
        {"id": "x", "preset": "system_action", "message": "m"}
    )
    assert failed["success"] is False
    assert failed["details"]["timeout_s"] == 321


def test_execute_request_forwards_timeout_to_provider():
    captured = {}

    class FakeProvider:
        def generate(self, message, history):
            return "ok", {}

    def fake_get_provider(args, system_instruction, temperature, json_mode):
        captured["timeout"] = args.timeout
        return FakeProvider()

    with mock.patch.object(
        ai_main, "get_provider", side_effect=fake_get_provider
    ):
        out = ai_main.execute_request({"message": "hi", "timeout_s": 42})

    assert out["success"] is True
    assert captured["timeout"] == 42

    bad = ai_main.execute_request({"message": "hi", "timeout_s": 0})
    assert bad["success"] is False
    assert "positive integer" in bad["error"]


def test_failed_request_does_not_change_history(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    seen = []

    def fake_executor(req):
        seen.append(list(req["history"]))
        if len(seen) == 1:
            return {
                "success": True,
                "response": {"ok": True},
                "updated_history": [
                    {"role": "user", "content": "u"},
                    {"role": "assistant", "content": "a"},
                ],
                "error": "",
            }
        return {"success": False, "error": "boom"}

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    ok = svc.handle_request(
        {"id": "w", "preset": "weather", "message": "m"}
    )
    assert ok["success"] is True
    assert len(svc.histories["weather"]) == 2

    failed = svc.handle_request(
        {"id": "w", "preset": "weather", "message": "m"}
    )
    assert failed["success"] is False
    assert len(svc.histories["weather"]) == 2
    assert seen[1] == svc.histories["weather"]


def test_non_serializable_response_and_stdout_pollution(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    responses = [
        {
            "success": True,
            "response": {"bad": object()},
            "updated_history": [],
            "error": "",
        },
        {
            "success": True,
            "response": {"ok": 1},
            "updated_history": [],
            "error": "",
        },
    ]

    def fake_executor(_req):
        print("NOISE FROM PROVIDER")
        return responses.pop(0)

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    stdin = io.StringIO(
        json.dumps({"id": "a", "preset": "weather", "message": "m"})
        + "\n"
        + json.dumps({"id": "b", "preset": "weather", "message": "m"})
        + "\n"
    )
    stdout = io.StringIO()
    stderr = io.StringIO()
    with contextlib.redirect_stderr(stderr):
        svc.run(stdin=stdin, stdout=stdout)

    lines = stdout.getvalue().splitlines()
    assert len(lines) == 2
    first = json.loads(lines[0])
    second = json.loads(lines[1])
    assert first["success"] is False
    assert first["details"]["error_type"] == "json"
    assert "serialize" in first["error"].lower()
    assert second == {
        "id": "b",
        "success": True,
        "response": {"ok": 1},
        "error": "",
    }
    assert "NOISE FROM PROVIDER" in stderr.getvalue()


def test_run_handles_broken_pipe(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    called = []

    def fake_executor(_req):
        called.append(1)
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": [],
            "error": "",
        }

    class BrokenStdout:
        def write(self, _data):
            raise BrokenPipeError()

        def flush(self):
            pass

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    stdin = io.StringIO(
        json.dumps({"id": "a", "preset": "weather", "message": "m"})
        + "\n"
        + json.dumps({"id": "b", "preset": "weather", "message": "m"})
        + "\n"
    )
    svc.run(stdin=stdin, stdout=BrokenStdout())
    assert len(called) == 1


def test_message_vars_validation_and_zero_id(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())

    def fake_executor(req):
        return {
            "success": True,
            "response": {"echo": req["message_vars"]},
            "updated_history": [],
            "error": "",
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    bad = svc.handle_request(
        {
            "id": 0,
            "preset": "idle_capsule",
            "message_key": "idle_capsule_bulk",
            "message_vars": [],
        }
    )
    assert bad["id"] == 0
    assert bad["success"] is False
    assert "message_vars must be a JSON object" in bad["error"]

    ok = svc.handle_request(
        {
            "id": 0,
            "preset": "idle_capsule",
            "message_key": "idle_capsule_bulk",
            "message_vars": {"count": 2},
        }
    )
    assert ok["id"] == 0
    assert ok["success"] is True
    assert ok["response"] == {"echo": {"count": 2}}


def test_run_handles_non_object_and_broken_lines(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    svc = service.AiService(
        config_path=cfg_path,
        executor=lambda _req: {
            "success": True,
            "response": {"ok": True},
            "updated_history": [],
            "error": "",
        },
    )
    stdin = io.StringIO(
        "[]\n"
        + "not json\n"
        + json.dumps({"id": "ok", "preset": "weather", "message": "m"})
        + "\n"
    )
    stdout = io.StringIO()
    svc.run(stdin=stdin, stdout=stdout)
    responses = [json.loads(line) for line in stdout.getvalue().splitlines()]
    assert len(responses) == 3
    assert responses[0]["success"] is False
    assert responses[0]["id"] is None
    assert responses[1]["success"] is False
    assert responses[2]["id"] == "ok"
    assert responses[2]["success"] is True


def test_config_reloads_on_change_and_clears_on_delete(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    seen_models = []

    def fake_executor(req):
        seen_models.append(req["model"])
        return {
            "success": True,
            "response": {"ok": True},
            "updated_history": [],
            "error": "",
        }

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    svc.handle_request(
        {"id": "s", "preset": "system_action", "message": "m"}
    )

    cfg = _base_config()
    cfg["systemAiModel"] = "model-two-longer"
    Path(cfg_path).write_text(
        json.dumps(cfg, ensure_ascii=False), encoding="utf-8"
    )
    svc.handle_request(
        {"id": "s", "preset": "system_action", "message": "m"}
    )
    assert seen_models == ["system-model", "model-two-longer"]

    Path(cfg_path).unlink()
    assert svc._load_app_config() == {}
    assert svc._cached_config is None


def test_error_is_redacted_and_truncated(tmp_path):
    cfg = _base_config()
    cfg["systemAiApiKey"] = "super-secret-key"
    cfg_path = _write_config(tmp_path, cfg)

    def fake_executor(_req):
        raise Exception("boom super-secret-key " + "x" * 3000)

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    response = svc.handle_request(
        {"id": "s", "preset": "system_action", "message": "m"}
    )
    assert response["success"] is False
    assert "super-secret-key" not in response["error"]
    assert "super-secret-key" not in response["details"]["error"]
    assert "***" in response["error"]
    assert response["details"]["error"].endswith("[truncated]")
    assert len(response["details"]["error"]) <= 2030


def test_executor_non_dict_returns_failure(tmp_path):
    cfg_path = _write_config(tmp_path, _base_config())
    svc = service.AiService(
        config_path=cfg_path, executor=lambda _req: []
    )
    response = svc.handle_request(
        {"id": "s", "preset": "system_action", "message": "m"}
    )
    assert response["success"] is False
    assert "invalid response payload" in response["error"]
    assert response["details"]["error_type"] == "provider"


def _install_fake_provider(monkeypatch, module_name, class_name):
    import types

    captured = {}

    class _FakeProvider:
        def __init__(self, **kwargs):
            captured.update(kwargs)

        def generate(self, message, history):
            return "{}", {}

    mod = types.ModuleType(module_name)
    setattr(mod, class_name, _FakeProvider)
    monkeypatch.setitem(sys.modules, module_name, mod)
    return captured


def test_persona_applied_true_for_all_presets_with_persona(monkeypatch):
    import types

    _install_fake_provider(monkeypatch, "gemini_provider", "GeminiProvider")

    presets = [
        "weather",
        "music",
        "todo",
        "boot_analyze",
        "boot_solution",
        "spike_analyze",
        "system_action",
        "idle_capsule",
    ]
    for preset in presets:
        args = types.SimpleNamespace(
            api_key="k",
            model="m",
            provider="gemini",
            base_url=None,
            preferred_language="English",
            user_persona=f"Persona for {preset}: sharp, funny, 2 lines max.",
            timeout=10,
        )
        stderr = io.StringIO()
        with contextlib.redirect_stderr(stderr):
            config.get_provider(
                args,
                config.PRESETS[preset]["system_instruction"],
                config.PRESETS[preset]["temperature"],
                config.PRESETS[preset]["json_mode"],
            )
        assert "persona_applied=True" in stderr.getvalue(), preset


def test_empty_persona_uses_neutral_fallback_and_warns(monkeypatch):
    import types

    captured = _install_fake_provider(
        monkeypatch, "gemini_provider", "GeminiProvider"
    )
    args = types.SimpleNamespace(
        api_key="k",
        model="m",
        provider="gemini",
        base_url=None,
        preferred_language="English",
        user_persona="   ",
        timeout=10,
    )
    stderr = io.StringIO()
    with contextlib.redirect_stderr(stderr):
        config.get_provider(
            args,
            config.PRESETS["weather"]["system_instruction"],
            config.PRESETS["weather"]["temperature"],
            True,
        )
    out = stderr.getvalue()
    assert "Active Persona is empty" in out
    assert "persona_applied=False" in out
    instruction = captured["system_instruction"]
    assert "{USER_PERSONA}" not in instruction
    assert "No Active Persona configured" in instruction


def test_diagnostics_never_leak_api_key(tmp_path):
    cfg = _base_config()
    cfg["aiProvider"] = "local"
    cfg["systemAiApiKey"] = "super-secret-key-12345"
    cfg["aiApiKey"] = "super-secret-key-12345"
    cfg_path = _write_config(tmp_path, cfg)

    def fake_executor(_req):
        raise RuntimeError("boom with super-secret-key-12345 inside")

    svc = service.AiService(config_path=cfg_path, executor=fake_executor)
    stderr = io.StringIO()
    with contextlib.redirect_stderr(stderr):
        result = svc.handle_request(
            {"id": "x", "preset": "weather", "message": "m"}
        )
    assert result["success"] is False
    assert "super-secret-key-12345" not in stderr.getvalue()
    assert "super-secret-key-12345" not in json.dumps(result)


def test_local_provider_uses_base_url_and_response_format():
    fake_response = mock.MagicMock()
    fake_response.json.return_value = {
        "choices": [{"message": {"content": '{"ok": true}'}}]
    }
    with mock.patch.object(
        local_provider.requests, "post", return_value=fake_response
    ) as post:
        provider = local_provider.LocalProvider(
            api_key="k",
            model="m",
            base_url="http://127.0.0.1:9999",
            system_instruction="sys",
            temperature=0.2,
            json_mode=True,
            timeout=30,
        )
        provider.generate("hello", [])

    assert post.call_args.args[0] == "http://127.0.0.1:9999/v1/chat/completions"
    assert post.call_args.kwargs["json"]["response_format"] == {
        "type": "json_object"
    }


def test_get_provider_passes_base_url_and_json_mode_to_local(monkeypatch):
    import types

    captured = _install_fake_provider(monkeypatch, "local_provider", "LocalProvider")
    args = types.SimpleNamespace(
        api_key="k",
        model="m",
        provider="local",
        base_url="http://127.0.0.1:9999",
        preferred_language="English",
        user_persona="persona",
        timeout=10,
    )
    with contextlib.redirect_stderr(io.StringIO()):
        config.get_provider(args, "sys {USER_PERSONA}", 0.5, True)
    assert captured["base_url"] == "http://127.0.0.1:9999"
    assert captured["json_mode"] is True


def test_ollama_host_defaults_to_cloud_with_key_and_local_without():
    import ollama_provider

    with mock.patch.object(ollama_provider, "Client"):
        cloud = ollama_provider.OllamaProvider(
            api_key="key", model="m", base_url=None
        )
        local = ollama_provider.OllamaProvider(
            api_key="", model="m", base_url=None
        )
    assert cloud.host == "https://ollama.com"
    assert local.host == "http://127.0.0.1:11434"


def test_openrouter_retries_only_on_response_format_rejection():
    import openrouter_provider

    class _Err(Exception):
        def __init__(self, message, status_code=None):
            super().__init__(message)
            self.status_code = status_code

    # Retry: 400 that explicitly blames response_format / json_object.
    assert openrouter_provider._is_response_format_unsupported(
        _Err("Bad Request: response_format json_object is not supported", 400)
    )
    assert openrouter_provider._is_response_format_unsupported(
        _Err("json_object mode unsupported by this model", 400)
    )
    assert openrouter_provider._is_response_format_unsupported(
        _Err("structured output is unsupported format", 400)
    )

    # No retry: unrelated 400 (model name, invalid message, ...).
    assert not openrouter_provider._is_response_format_unsupported(
        _Err("Bad Request: model not found", 400)
    )
    assert not openrouter_provider._is_response_format_unsupported(
        _Err("invalid message: messages must be non-empty", 400)
    )

    # No retry: timeouts, 429, 5xx even if text mentions response_format.
    assert not openrouter_provider._is_response_format_unsupported(
        _Err("response_format failed", 429)
    )
    assert not openrouter_provider._is_response_format_unsupported(
        _Err("response_format failed", 503)
    )
    assert not openrouter_provider._is_response_format_unsupported(
        _Err("response_format failed", None)
    )


def _valid_system_action_payload():
    import uuid

    def item(fmt=None, text=None):
        if text is None:
            text = uuid.uuid4().hex[:10]
            if fmt == "question":
                text += "?"
            elif fmt == "fake_log":
                text += ": log line"
        entry = {"text": text, "emotion": "thinking"}
        if fmt is not None:
            entry["format"] = fmt
        return entry

    from prompts import system_action as sa

    data = {}
    for key in sa.SINGLE_KEYS:
        data[key] = item()
    battery_warnings = {
        15: "Save your work, the system may shut down soon",
        8: "Back up your files, the session may be lost",
        3: "Preserve open documents, power may turn off now",
    }
    for level in sa.BATTERY_LEVELS:
        key = f"battery_{level}"
        if level in battery_warnings:
            data[key] = item(text=battery_warnings[level])
        else:
            data[key] = item()
    for key in sa.ARRAY_KEYS:
        formats = sa.SUSTAINED_FORMATS if key.endswith("_sustained") else sa.INITIAL_FORMATS
        data[key] = [item(fmt) for fmt in formats]
    return data


def _system_action_request():
    return {
        "preset": "system_action",
        "message": "Generate system action responses",
        "json_mode": True,
        "provider": "local",
        "preferred_language": "English",
        "user_persona": "Sharp, sarcastic voice.",
        "api_key": "k",
        "model": "m",
    }


def test_system_action_is_generated_in_batches_and_merged():
    from prompts import system_action as sa

    payload = _valid_system_action_payload()
    payload["unexpected_key"] = {"text": "x", "emotion": "thinking"}
    calls = []

    class FakeLLM:
        def generate(self, message, history):
            return json.dumps(payload), {}

    def fake_get_provider(args, system_instruction, temperature, json_mode):
        calls.append(system_instruction)
        return FakeLLM()

    stderr = io.StringIO()
    with (
        mock.patch.object(ai_main, "get_provider", side_effect=fake_get_provider),
        contextlib.redirect_stderr(stderr),
    ):
        out = ai_main.execute_request(_system_action_request())

    assert out["success"] is True, out
    assert len(calls) == len(sa.BATCH_GROUPS)
    assert len(set(calls)) == len(calls)
    for prompt in calls:
        assert "{USER_PERSONA}" in prompt
    response = out["response"]
    assert set(response) == set(sa.ALL_KEYS)
    assert "unexpected_key" not in response
    assert "[Validator] Quality warnings:" not in stderr.getvalue()


def test_system_action_batch_invalid_json_fails_request():
    class FakeLLM:
        def generate(self, message, history):
            return "this is not json", {}

    def fake_get_provider(args, system_instruction, temperature, json_mode):
        return FakeLLM()

    with mock.patch.object(
        ai_main, "get_provider", side_effect=fake_get_provider
    ):
        out = ai_main.execute_request(_system_action_request())

    assert out["success"] is False
    assert "system_action batch" in out["error"]


def test_system_action_missing_batch_keys_warns_but_merges():
    payload = _valid_system_action_payload()

    class FakeLLM:
        def generate(self, message, history):
            return json.dumps(payload), {}

    def fake_get_provider(args, system_instruction, temperature, json_mode):
        llm = FakeLLM()
        if "temp_alerts_sustained" in system_instruction:
            llm.generate = lambda message, history: ("{}", {})
        return llm

    stderr = io.StringIO()
    with (
        mock.patch.object(ai_main, "get_provider", side_effect=fake_get_provider),
        contextlib.redirect_stderr(stderr),
    ):
        out = ai_main.execute_request(_system_action_request())

    assert out["success"] is True, out
    assert "temp_alerts_sustained" not in out["response"]
    assert "WARNING: system_action batches missing keys" in stderr.getvalue()
