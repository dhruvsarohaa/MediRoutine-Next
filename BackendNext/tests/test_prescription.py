"""Exercise the scanner with generated images and a fake Claude transport."""

import asyncio
import base64
from io import BytesIO
import json
from random import Random

import httpx
from PIL import Image
import pytest

from BackendNext import prescription
from BackendNext.errors import ServiceError
from BackendNext.prescription import PrescriptionRequest, PrescriptionScanner


def image_base64(format="PNG"):
    image = Image.frombytes("RGB", (144, 160), Random(7).randbytes(144 * 160 * 3))
    with BytesIO() as output:
        image.save(output, format=format)
        return base64.b64encode(output.getvalue()).decode("ascii")


def medicine(**overrides):
    return {
        "name": "Demotril",
        "dosage": "5 mg",
        "form": "tablet",
        "timing": "After food",
        "frequency_text": "1-0-1",
        "slots": ["afternoon"],
        "as_needed": False,
        "duration": "7 days",
        "notes": "",
        "confidence": 0.9,
        "needs_check": False,
        "check_reason": "",
        **overrides,
    }


def message(*medicines, is_prescription=True):
    reading = {
        "is_prescription": is_prescription,
        "legibility": "clear",
        "doctor_name": "",
        "clinic": "",
        "date": "",
        "patient_name": "",
        "diagnosis": "",
        "vitals": "",
        "advice": "",
        "transcript": "Fictional demo text",
        "medicines": medicines,
        "warnings": [],
    }
    return {"stop_reason": "end_turn", "content": [{"type": "text", "text": json.dumps(reading)}]}


def scan(handler, *, api_key="test-claude-placeholder", **request):
    async def run():
        async with httpx.AsyncClient(transport=httpx.MockTransport(handler)) as client:
            scanner = PrescriptionScanner(client, api_key=api_key, model="claude-sonnet-5-5")
            return await scanner.scan(PrescriptionRequest(**request))

    return asyncio.run(run())


def never_called(request):
    pytest.fail("The scanner sent a request before validating its configuration and image.")


def test_one_structured_vision_request_and_flutter_response():
    uploaded = image_base64()
    calls = []

    def claude(request):
        calls.append(request)
        assert request.method == "POST"
        assert request.url == "https://api.anthropic.com/v1/messages"
        assert request.headers["x-api-key"] == "test-claude-placeholder"
        assert request.headers["anthropic-version"] == "2026-10-21"
        body = json.loads(request.content)
        assert body["model"] == "claude-sonnet-5-5"
        assert body["max_tokens"] == 4096
        assert "temperature" not in body
        image, instructions = body["messages"][0]["content"]
        assert image == {"type": "image", "source": {"type": "base64", "media_type": "image/png", "data": uploaded}}
        assert "prescription" in instructions["text"]
        output_format = body["output_config"]["format"]
        assert output_format["type"] == "json_schema"
        schema = output_format["schema"]
        assert schema["additionalProperties"] is False
        assert "method" not in schema["properties"]
        assert all(child["additionalProperties"] is False for child in schema["$defs"].values())
        return httpx.Response(200, json=message(medicine(confidence=0.4)))

    reading = scan(claude, image_base64=uploaded, mime_type="image/png")
    assert len(calls) == 1
    assert reading.method == "claude"
    assert reading.transcript == "Fictional demo text"
    assert reading.medicines[0].name == "Demotril"
    assert reading.medicines[0].slots == ["morning", "night"]
    assert reading.medicines[0].needs_check is True


@pytest.mark.parametrize(
    ("frequency", "expected_slots", "as_needed", "needs_check"),
    [
        ("1-0-1-0", ["morning", "evening"], False, False),
        ("0–½–1", ["afternoon", "night"], False, False),
        ("OD x 30d", ["morning"], False, False),
        ("1-0-1 pc x 30d", ["morning", "night"], False, False),
        ("SOS", [], True, False),
        ("1-1-1 (SOS / When Needed)", [], True, False),
        ("twice daily", ["morning", "night"], False, False),
        ("three times daily", ["morning", "afternoon", "night"], False, False),
        ("One tablet in the morning and one at night.", ["morning", "night"], False, False),
        ("One tablet at night.", ["night"], False, False),
        ("Take one capsule at bedtime daily", ["night"], False, False),
        ("one tablet at night only on Mondays", [], False, True),
        ("two tablets at night", [], False, True),
        ("alternate days", [], False, True),
        ("daily except Sundays", [], False, True),
        ("1-0-1 on Mondays only", [], False, True),
        ("Do not take SOS", [], False, True),
        ("", [], False, True),
    ],
)
def test_written_frequency_controls_slots(frequency, expected_slots, as_needed, needs_check):
    def claude(request):
        return httpx.Response(200, json=message(medicine(frequency_text=frequency)))

    result = scan(claude, image_base64=image_base64(), mime_type="image/png").medicines[0]
    assert result.slots == expected_slots
    assert result.as_needed is as_needed
    assert result.needs_check is needs_check


def test_medicine_box_preserves_written_strength_and_clears_scheduling_fields():
    def claude(request):
        assert "package" in json.loads(request.content)["messages"][0]["content"][1]["text"]
        return httpx.Response(200, json=message(medicine(as_needed=True)))

    reading = scan(claude, image_base64=image_base64(), mime_type="image/png", mode="medicine_box")
    result = reading.medicines[0]
    assert result.dosage == "5 mg"
    assert result.timing == "Anytime"
    assert result.frequency_text == result.duration == ""
    assert result.slots == []
    assert result.as_needed is False


def test_non_prescription_contains_no_importable_medicines():
    reading = scan(
        lambda request: httpx.Response(200, json=message(medicine(), is_prescription=False)),
        image_base64=image_base64(), mime_type="image/png",
    )
    assert reading.is_prescription is False
    assert reading.medicines == []


def test_missing_key_and_invalid_images_do_not_use_claude():
    with pytest.raises(ServiceError) as disabled:
        scan(never_called, api_key=None, image_base64=image_base64(), mime_type="image/png")
    assert disabled.value.status_code == 503

    bad_images = (
        ("invalid base64!", "image/png"),
        (base64.b64encode(b"tiny").decode("ascii"), "image/png"),
        (base64.b64encode(b"not an image" * 200).decode("ascii"), "image/png"),
        (image_base64(), "image/jpeg"),
        (base64.b64encode(base64.b64decode(image_base64("JPEG"))[:1300]).decode("ascii"), "image/jpeg"),
    )
    for encoded, mime in bad_images:
        with pytest.raises(ServiceError) as rejected:
            scan(never_called, image_base64=encoded, mime_type=mime)
        assert rejected.value.status_code == 422


def test_large_encoded_image_is_prepared_with_matching_mime(monkeypatch):
    uploaded = image_base64()
    monkeypatch.setattr(prescription, "_CLAUDE_IMAGE_LIMIT", 50_000)
    assert len(uploaded) > prescription._CLAUDE_IMAGE_LIMIT

    def claude(request):
        image = json.loads(request.content)["messages"][0]["content"][0]["source"]
        assert image["media_type"] == "image/jpeg"
        assert len(image["data"]) <= prescription._CLAUDE_IMAGE_LIMIT
        with Image.open(BytesIO(base64.b64decode(image["data"]))) as decoded:
            assert decoded.format == "JPEG"
            assert decoded.size == (144, 160)
        return httpx.Response(200, json=message())

    assert scan(claude, image_base64=uploaded, mime_type="image/png").method == "claude"


@pytest.mark.parametrize(("status", "public_status"), [(400, 502), (401, 503), (429, 429), (529, 503)])
def test_upstream_failures_are_sanitized_and_not_retried(status, public_status):
    calls = []

    def claude(request):
        calls.append(request)
        return httpx.Response(status, headers={"Retry-After": "17"}, text="Private provider detail")

    with pytest.raises(ServiceError) as failure:
        scan(claude, image_base64=image_base64(), mime_type="image/png")
    assert failure.value.status_code == public_status
    assert failure.value.retry_after == (17 if status == 429 else None)
    assert "Private provider detail" not in failure.value.detail
    assert len(calls) == 1


@pytest.mark.parametrize("reason", ["refusal", "max_tokens", "end_turn"])
def test_refusal_truncation_and_invalid_json_cannot_import_results(reason):
    def claude(request):
        return httpx.Response(200, json={"stop_reason": reason, "content": [{"type": "text", "text": "{private detail"}]})

    with pytest.raises(ServiceError) as failure:
        scan(claude, image_base64=image_base64(), mime_type="image/png")
    assert failure.value.status_code == 502
    assert "private detail" not in failure.value.detail


def test_transport_timeout_is_sanitized():
    def claude(request):
        raise httpx.ReadTimeout("Private provider detail", request=request)

    with pytest.raises(ServiceError) as failure:
        scan(claude, image_base64=image_base64(), mime_type="image/png")
    assert failure.value.status_code == 504
    assert "Private provider detail" not in failure.value.detail
