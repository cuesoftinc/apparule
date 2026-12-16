"""Cutting one wearer out of a picture of several (worker/isolate.py): the Vertex AI call is a fake `post`."""

from __future__ import annotations

import base64
import io

import pytest

pytest.importorskip("PIL")

from PIL import Image  # noqa: E402

from worker.isolate import GeminiIsolate, IsolateError, prompt  # noqa: E402


def _jpeg(size=(600, 900), rgb=(110, 130, 140)) -> bytes:
    out = io.BytesIO()
    Image.new("RGB", size, rgb).save(out, "JPEG")
    return out.getvalue()


def _answer(data: bytes, mime: str = "image/png") -> dict:
    return {"candidates": [{"content": {"parts": [{"text": "Here it is"}, {"inlineData": {"mimeType": mime, "data": base64.b64encode(data).decode()}}]}}]}


def _isolate(replies: list, waits=(0.0, 0.0, 0.0)):
    calls, slept = [], []

    def post(url, headers, body, timeout):
        calls.append((url, body))
        reply = replies[min(len(calls) - 1, len(replies) - 1)]
        if isinstance(reply, Exception):
            raise reply
        return reply

    iso = GeminiIsolate(project="p", post=post, credentials=lambda: ("adc", lambda: "token"), sleep=slept.append, waits=waits)
    return iso, calls, slept


def test_the_wearer_comes_back_as_a_jpeg_and_the_model_is_told_the_box_and_the_garment():
    iso, calls, _ = _isolate([(200, _answer(_jpeg()))])
    out = iso(_jpeg((1350, 1688), (90, 60, 40)), [207, 360, 1000, 629], "the second woman from the left")
    assert out[:3] == b"\xff\xd8\xff" and Image.open(io.BytesIO(out)).size == (600, 900)
    url, body = calls[0]
    assert url.endswith("/projects/p/locations/global/publishers/google/models/gemini-3.1-flash-image:generateContent")
    assert body["generationConfig"]["responseModalities"] == ["IMAGE"]
    text = body["contents"][0]["parts"][1]["text"]
    assert "[207, 360, 1000, 629]" in text and "(the second woman from the left)" in text and "Lace" not in text and "Do not change" in text
    sent = Image.open(io.BytesIO(base64.b64decode(body["contents"][0]["parts"][0]["inlineData"]["data"])))
    assert max(sent.size) <= 1536


def test_a_busy_model_is_asked_again_and_then_given_up_on():
    iso, calls, slept = _isolate([(429, {}), (503, {}), (200, _answer(_jpeg()))], waits=(1.0, 2.0, 3.0))
    assert iso(_jpeg(), [0, 0, 1000, 1000])[:3] == b"\xff\xd8\xff" and slept == [1.0, 2.0] and len(calls) == 3
    gone, calls, slept = _isolate([(429, {})], waits=(1.0, 2.0))
    with pytest.raises(IsolateError, match="could not be cut out"):
        gone(_jpeg(), [0, 0, 1000, 1000])
    assert len(calls) == 3 and slept == [1.0, 2.0]


def test_a_refusal_or_an_answer_without_a_usable_picture_fails_at_once():
    for reply in ((400, {}), (200, {"candidates": [{"content": {"parts": [{"text": "I cannot"}]}}]}), (200, _answer(b"not a picture")), (200, _answer(_jpeg((40, 40))))):
        iso, calls, slept = _isolate([reply])
        with pytest.raises(IsolateError):
            iso(_jpeg(), [0, 0, 1000, 1000])
        assert len(calls) == 1 and slept == []


def test_no_credentials_fail_without_a_call():
    def broken():
        raise RuntimeError("no adc")

    iso = GeminiIsolate(post=lambda *a: (200, {}), credentials=broken)
    with pytest.raises(IsolateError, match="credentials"):
        iso(_jpeg(), [0, 0, 1000, 1000])


def test_the_prompt_names_one_person_and_a_white_ground():
    text = prompt([1, 2, 3, 4])
    assert "only the one person" in text and "plain white" in text and "()" not in text
