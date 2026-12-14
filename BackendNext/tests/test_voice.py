"""Exercise Gemini voice contracts with mocked HTTP and synthetic messages."""

import asyncio
import base64
import json

import httpx
import pytest

from BackendNext.claude_voice import ClaudeVoiceAgent
from BackendNext.errors import ServiceError
from BackendNext.voice import AgentRequest, ChatRequest, GeminiVoice, TranscribeRequest

MODEL = "gemini-3.5-flash-lite"


def use_voice(handler, operation, keys=("fixture-a",), model=MODEL):
    async def run():
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            return await operation(GeminiVoice(client, keys=keys, model=model))

    return asyncio.run(run())


def native_reply(text):
    return httpx.Response(
        200,
        json={"candidates": [{"content": {"parts": [{"text": text}]}}]},
    )


def agent_reply(message):
    return httpx.Response(200, json={"choices": [{"message": message}]})


def tool_call(name, id_, extra_content=None):
    result = {
        "id": id_,
        "type": "function",
        "function": {"name": name, "arguments": "{}"},
    }
    if extra_content:
        result["extra_content"] = extra_content
    return result


def test_optional_claude_agent_completes_parallel_tool_round_in_output_language():
    payloads = []

    def handler(request):
        assert str(request.url) == "https://api.anthropic.com/v1/messages"
        assert request.headers["x-api-key"] == "fictional-claude"
        payload = json.loads(request.content)
        payloads.append(payload)
        assert payload["model"] == "claude-haiku-5-5"
        assert payload["output_config"] == {"effort": "low"}
        assert payload["thinking"] == {"type": "disabled"}
        assert any(tool["name"] == "clinic_bookings" for tool in payload["tools"])
        if len(payloads) == 1:
            return httpx.Response(200, json={"stop_reason": "tool_use", "content": [
                {"type": "tool_use", "id": "toolu_schedule", "name": "get_today_schedule", "input": {}},
                {"type": "tool_use", "id": "toolu_medicines", "name": "get_medicines", "input": {}},
            ]})
        assert payload["messages"][-2]["content"] == [
            {"type": "tool_use", "id": "toolu_schedule", "name": "get_today_schedule", "input": {}},
            {"type": "tool_use", "id": "toolu_medicines", "name": "get_medicines", "input": {}},
        ]
        assert payload["messages"][-1] == {"role": "user", "content": [
            {"type": "tool_result", "tool_use_id": "toolu_schedule", "content": '[]'},
            {"type": "tool_result", "tool_use_id": "toolu_medicines", "content": '[]'},
        ]}
        return httpx.Response(200, json={"stop_reason": "end_turn", "content": [
            {"type": "text", "text": "आज आपकी कोई दवा निर्धारित नहीं है।"},
        ]})

    async def run():
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            voice = GeminiVoice(
                client, keys=("fixture-gemini",), model=MODEL,
                claude_agent=ClaudeVoiceAgent(client, api_key="fictional-claude"),
            )
            question = {"role": "user", "content": "Show today's schedule and medicines"}
            step = await voice.agent(AgentRequest(messages=[question], language_code="hi-IN", action_version=8))
            answer = await voice.agent(AgentRequest(messages=[
                question, step.assistant_message,
                *({"role": "tool", "tool_call_id": call.id, "content": "[]"} for call in step.tool_calls),
            ], language_code="hi-IN", action_version=8))
            assert answer.answer == "आज आपकी कोई दवा निर्धारित नहीं है।"
            assert answer.language_code == "hi-IN"

    asyncio.run(run())


@pytest.mark.parametrize("version", [1, 2, 3, 4, 5, 6, 7, 8])
def test_action_catalog_preserves_legacy_clients_and_exposes_new_actions(version):
    def handler(request):
        definitions = {tool["function"]["name"]: tool["function"]["parameters"]
                       for tool in json.loads(request.content)["tools"]}
        required = definitions["add_medicine"]["required"]
        assert ("times" in required) == (version >= 2)
        assert ("time" in required) == (version == 1)
        screens = definitions["open_screen"]["properties"]["screen"]["enum"]
        assert ("bookings" in screens) == (version >= 2)
        assert ("find_doctors" in definitions) == (version >= 2)
        assert ("create_vault_qr" in definitions) == (version >= 2)
        assert ("set_doses_taken" in definitions) == (version >= 3)
        assert ("mark_dose" in definitions) == (version < 3)
        assert ("open_medicine_schedule" in definitions) == (version >= 3)
        assert ("remove_medicine" in definitions) == (version >= 3)
        assert ("medicine_stock" in screens) == (version >= 3)
        assert ("reminder_settings" in screens) == (version >= 3)
        assert ("stock_before" in definitions["refill_medicine"]["required"]) == (version >= 3)
        assert all((tool in definitions) == (version >= 4)
                   for tool in ("doctor_listing", "clinic_bookings", "verify_doctor_registration"))
        assert all((tool in definitions) == (version >= 5)
                   for tool in ("vault_records", "start_scan", "revoke_vault_qr"))
        assert ("member_id" in definitions["get_documents"].get("properties", {})) == (version >= 5)
        assert all((tool in definitions) == (version >= 6)
                   for tool in ("family_profile", "family_sync", "account_details"))
        assert all((tool in definitions) == (version >= 7)
                   for tool in ("health_vitals", "emergency_contacts", "open_sos"))
        assert all((tool in definitions) == (version >= 8)
                   for tool in ("insurance_policy", "compare_insurance", "govt_scheme", "medicine_savings", "diet_plan"))
        return agent_reply({"content": "Done", "tool_calls": [tool_call("find_doctors", "fixture") ]})

    result = use_voice(handler, lambda voice: voice.agent(AgentRequest(
        action_version=version, messages=[{"role": "user", "content": "Find a heart specialist nearby"}],
    )))
    assert bool(result.tool_calls) == (version >= 2)


def test_chat_uses_native_api_and_retains_reply_shape():
    def handler(request):
        assert request.url.host == "generativelanguage.googleapis.com"
        assert request.url.path == f"/v1beta/models/{MODEL}:generateContent"
        assert not request.url.query
        assert request.headers["x-goog-api-key"] == "fixture-a"
        body = json.loads(request.content)
        assert body["generationConfig"]["thinkingConfig"] == {"thinkingLevel": "minimal"}
        assert len(body["contents"]) == 17
        assert body["contents"][0]["parts"][0]["text"] == "turn 4"
        assert "fixture context" in body["systemInstruction"]["parts"][0]["text"]
        assert "Hindi (hi-IN)" in body["systemInstruction"]["parts"][0]["text"]
        return native_reply(
            '{"answer":"**नमस्ते।**","category":"General Health","is_emergency":false,'
            '"action":"","language_code":"en-IN"}'
        )

    request = ChatRequest(
        question="How can I open my profile?",
        history=[
            {"role": "user" if index % 2 == 0 else "assistant", "content": f"turn {index}"}
            for index in range(20)
        ],
        language_code="hi-IN",
        health_context="fixture context",
    )
    reply = use_voice(handler, lambda voice: voice.chat(request))
    assert reply.model_dump() == {
        "answer": "नमस्ते।",
        "category": "General Health",
        "is_emergency": False,
        "action": None,
        "language_code": "hi-IN",
    }


@pytest.mark.parametrize(("model", "effort"), [
    (MODEL, "minimal"),
    ("gemini-3.8-flash", "low"),
])
def test_agent_round_trips_signed_tool_call_and_discards_unknown_calls(model, effort):
    signature = {"google": {"thought_signature": "fixture-signature"}}
    seen = []

    def handler(request):
        assert request.url.path == "/v1beta/openai/chat/completions"
        assert request.headers["Authorization"] == "Bearer fixture-a"
        body = json.loads(request.content)
        assert body["model"] == model
        assert body["reasoning_effort"] == effort
        assert "get_health_profile" in [tool["function"]["name"] for tool in body["tools"]]
        seen.append(body["messages"])
        if len(seen) == 1:
            return agent_reply({
                "tool_calls": [
                    tool_call("get_health_profile", "fixture-call", signature),
                    tool_call("unsupported_tool", "discard-this"),
                ],
            })
        return agent_reply({"content": "**Profile read.**"})

    async def operation(voice):
        messages = [{"role": "user", "content": "Read my profile."}]
        request = AgentRequest(messages=messages, snapshot={"today_schedule": []})
        first = await voice.agent(request)
        assert [call.model_dump() for call in first.tool_calls] == [
            {"id": "fixture-call", "name": "get_health_profile", "arguments": {}}
        ]
        assert first.assistant_message is not None
        echo = first.assistant_message["tool_calls"][0]
        assert echo["extra_content"] == signature
        messages += [
            first.assistant_message,
            {"role": "tool", "tool_call_id": "fixture-call", "content": '{"fixture":true}'},
        ]
        second = await voice.agent(AgentRequest(messages=messages))
        return second

    reply = use_voice(handler, operation, model=model)
    assert reply.answer == "Profile read."
    assert "today_schedule" in seen[0][0]["content"]
    assert seen[1][-2]["tool_calls"][0]["extra_content"] == signature
    assert seen[1][-1]["content"] == '{"fixture":true}'


def test_agent_turns_unsigned_tool_history_into_text():
    def handler(request):
        messages = json.loads(request.content)["messages"]
        assert "tool_calls" not in messages[-2]
        assert "get_health_profile" in messages[-2]["content"]
        assert messages[-1] == {"role": "user", "content": '[App result: {"fixture":true}]'}
        return agent_reply({"content": "Profile read."})

    request = AgentRequest(messages=[
        {"role": "user", "content": "Read my profile."},
        {"role": "assistant", "tool_calls": [tool_call("get_health_profile", "old-call")]},
        {"role": "tool", "tool_call_id": "old-call", "content": '{"fixture":true}'},
    ])
    assert use_voice(handler, lambda voice: voice.agent(request)).answer == "Profile read."


@pytest.mark.parametrize("corrected", ["ನಮಸ್ಕಾರ!", "নমস্কার!"])
def test_agent_corrects_a_reply_in_the_wrong_script(corrected):
    seen = []

    def handler(request):
        seen.append(request.url.path)
        if len(seen) == 1:
            return agent_reply({"content": "নমস্কার!"})
        body = json.loads(request.content)
        assert "Kannada (kn-IN)" in body["systemInstruction"]["parts"][0]["text"]
        assert body["contents"][0]["parts"][0]["text"] == "নমস্কার!"
        return native_reply(corrected)

    request = AgentRequest(
        language_code="kn-IN", messages=[{"role": "user", "content": "Say hello."}]
    )
    if corrected == "ನಮಸ್ಕಾರ!":
        response = use_voice(handler, lambda voice: voice.agent(request))
        assert response.answer == "ನಮಸ್ಕಾರ!" and response.language_code == "kn-IN"
    else:
        with pytest.raises(ServiceError) as error:
            use_voice(handler, lambda voice: voice.agent(request))
        assert error.value.status_code == 502
    assert seen == ["/v1beta/openai/chat/completions", f"/v1beta/models/{MODEL}:generateContent"]


def test_chat_keeps_an_answer_with_a_medicine_name_in_latin_script():
    def handler(request):
        body = json.loads(request.content)
        assert body["generationConfig"]["responseMimeType"] == "application/json"
        return native_reply('{"answer":"ಈ ಔಷಧದ ಹೆಸರು Metformin.","category":"General Health"}')

    request = ChatRequest(question="Which name did I type?", language_code="kn-IN")
    assert use_voice(handler, lambda voice: voice.chat(request)).answer == "ಈ ಔಷಧದ ಹೆಸರು Metformin."


def test_emergency_chat_and_agent_do_not_need_provider():
    def handler(_request):
        pytest.fail("An emergency should be handled before any model call.")

    async def operation(voice):
        text = "I have chest pain."
        chat = await voice.chat(ChatRequest(question=text))
        agent = await voice.agent(AgentRequest(messages=[{"role": "user", "content": text}]))
        assert chat.category == "Emergency"
        assert all(reply.is_emergency and "112" in reply.answer for reply in (chat, agent))

    use_voice(handler, operation, keys=())


def test_transcription_preserves_audio_and_uses_minimal_thinking():
    audio = base64.b64encode(b"synthetic audio fixture").decode("ascii")

    def handler(request):
        body = json.loads(request.content)
        assert request.headers["x-goog-api-key"] == "fixture-a"
        assert body["generationConfig"]["thinkingConfig"] == {"thinkingLevel": "minimal"}
        assert body["contents"][0]["parts"][1] == {
            "inline_data": {"mime_type": "audio/wav", "data": audio}
        }
        return native_reply("Hello from the test.")

    request = TranscribeRequest(audio_base64=audio, mime_type="Audio/WAV; codecs=pcm")
    reply = use_voice(handler, lambda voice: voice.transcribe(request))
    assert reply.model_dump(exclude_none=True) == {"text": "Hello from the test."}


@pytest.mark.parametrize(("text", "answer", "expected"), [
    ("Say hello and goodbye.", "Hello. Goodbye.", "Hello. Goodbye."),
    ("Show my previous bookings.", "", None),
    ("I am having chest pain.", "Hello.", None),
    ("Say hello.", "नमस्ते।", None),
])
def test_spoken_turn_can_answer_without_an_agent_call(text, answer, expected):
    audio = base64.b64encode(b"synthetic audio fixture").decode("ascii")
    calls = []

    def handler(request):
        body = json.loads(request.content)
        calls.append(body)
        assert body["generationConfig"]["responseMimeType"] == "application/json"
        assert "saved records" in body["systemInstruction"]["parts"][0]["text"]
        return native_reply(json.dumps({"text": text, "answer": answer}))

    request = TranscribeRequest(audio_base64=audio, reply_language_code="en-IN")
    turn = use_voice(handler, lambda voice: voice.transcribe(request))
    assert turn.text == text
    assert (turn.reply.answer if turn.reply else None) == expected
    assert len(calls) == 1


def test_fails_over_and_skips_unusable_keys_on_the_next_turn():
    used = []

    def handler(request):
        key = request.headers["x-goog-api-key"]
        used.append(key)
        if key == "fixture-a":
            return httpx.Response(429, headers={"Retry-After": "45"})
        if key == "fixture-b":
            return httpx.Response(
                400, json={"error": {"details": [{"reason": "API_KEY_INVALID"}]}}
            )
        return native_reply("Hello.")

    async def operation(voice):
        for _ in range(2):
            assert (await voice.chat(ChatRequest(question="Hello."))).answer == "Hello."

    use_voice(handler, operation, keys=("fixture-a", "fixture-b", "fixture-c", "fixture-c"))
    assert used == ["fixture-a", "fixture-b", "fixture-c", "fixture-c"]


def test_all_rate_limited_keys_send_safe_retry_after():
    def handler(_request):
        return httpx.Response(429, headers={"Retry-After": "40"}, text="private provider text")

    with pytest.raises(ServiceError) as failure:
        use_voice(handler, lambda voice: voice.chat(ChatRequest(question="Hello.")))
    assert failure.value.status_code == 503
    assert failure.value.retry_after == 40
    assert "private provider text" not in failure.value.detail


@pytest.mark.parametrize("mode,expected", [("provider", 502), ("timeout", 504), ("empty", 502)])
def test_provider_failures_do_not_expose_upstream_text(mode, expected):
    def handler(request):
        if mode == "timeout":
            raise httpx.ReadTimeout("private provider text", request=request)
        if mode == "empty":
            return native_reply(" ")
        return httpx.Response(503, text="private provider text")

    with pytest.raises(ServiceError) as failure:
        use_voice(handler, lambda voice: voice.chat(ChatRequest(question="Hello.")))
    assert failure.value.status_code == expected
    assert "private provider text" not in failure.value.detail


def test_invalid_audio_is_rejected_before_any_provider_request():
    def handler(_request):
        pytest.fail("Invalid base64 should not reach Gemini.")

    with pytest.raises(ServiceError) as failure:
        use_voice(handler, lambda voice: voice.transcribe(TranscribeRequest(audio_base64="%%%")))
    assert failure.value.status_code == 422
