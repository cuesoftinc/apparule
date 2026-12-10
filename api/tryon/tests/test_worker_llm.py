"""Gemini first, Claude as the fallback: every way a Gemini call can miss, and every way both can fail. The models are fakes."""

from __future__ import annotations

import pytest

from worker.llm import GeminiMiss, GeminiThenClaude, GeminiVertex, RejectedAnswer, VertexHealth, endpoint

PICS = [("image/png", b"png")]


class Clock:
    def __init__(self):
        self.now = 100.0

    def __call__(self):
        return self.now


def gemini_ok(text="gemini says"):
    return {"candidates": [{"content": {"role": "model", "parts": [{"text": text}]}, "finishReason": "STOP"}]}


def vertex(status=200, data=None, raises=None, creds=None, **kw):
    sent = []

    def post(url, headers, body, timeout):
        sent.append((url, headers, body, timeout))
        if raises:
            raise raises
        return status, gemini_ok() if data is None else data

    return GeminiVertex(post=post, credentials=creds or (lambda: ("proj", lambda: "tok")), **kw), sent


def chain(gemini, claude_text="claude says", claude_raises=None, **kw):
    calls = []

    def claude(prompt, pictures, timeout):
        calls.append(timeout)
        if claude_raises:
            raise claude_raises
        return claude_text

    return GeminiThenClaude(gemini, claude, **kw), calls


def test_gemini_answers_and_claude_is_not_asked():
    g, sent = vertex()
    c, claude_calls = chain(g)
    assert c("p", PICS) == "gemini says" and claude_calls == []
    url, headers, body, timeout = sent[0]
    assert url == "https://aiplatform.googleapis.com/v1/projects/proj/locations/global/publishers/google/models/gemini-3.1-flash-lite:generateContent"
    assert headers["Authorization"] == "Bearer tok"
    assert body["contents"][0]["parts"][0] == {"inlineData": {"mimeType": "image/png", "data": "cG5n"}} and body["contents"][0]["parts"][-1] == {"text": "p"}
    assert body["generationConfig"]["thinkingConfig"] == {"thinkingLevel": "minimal"} and timeout == pytest.approx(48.0)


def test_a_regional_location_has_its_own_host():
    assert endpoint("p", "us-central1", "m").startswith("https://us-central1-aiplatform.googleapis.com/v1/projects/p/locations/us-central1/")


@pytest.mark.parametrize(
    "kwargs",
    [
        {"raises": TimeoutError("slow")},
        {"raises": ConnectionError("down")},
        {"status": 429, "data": {}},
        {"status": 500, "data": {}},
        {"status": 503, "data": {}},
        {"status": 403, "data": {}},
        {"status": 404, "data": {}},
        {"status": 400, "data": {}},
        {"data": {"promptFeedback": {"blockReason": "SAFETY"}}},
        {"data": {"candidates": [{"finishReason": "SAFETY"}]}},
        {"data": {"candidates": [{"finishReason": "PROHIBITED_CONTENT"}]}},
        {"data": {"candidates": [{"content": {"parts": [{"text": "x"}]}}]}},
        {"data": {"candidates": [{"content": {"parts": []}, "finishReason": "STOP"}]}},
        {"data": {"candidates": [{"content": {"parts": [{"text": "hmm", "thought": True}]}, "finishReason": "STOP"}]}},
        {"data": {}},
    ],
)
def test_claude_answers_when_gemini_misses_in_any_way(kwargs):
    g, _ = vertex(**kwargs)
    c, claude_calls = chain(g)
    assert c("p", PICS) == "claude says" and len(claude_calls) == 1


def test_claude_answers_when_there_are_no_credentials():
    def no_creds():
        raise RuntimeError("no adc")

    g, sent = vertex(creds=no_creds)
    c, _ = chain(g)
    assert c("p", PICS) == "claude says" and sent == []
    g, _ = vertex(creds=lambda: ("", lambda: "tok"))
    assert chain(g)[0]("p", PICS) == "claude says"


def test_the_project_setting_wins_over_the_credentials_project():
    g, sent = vertex(project="mine", location="us-central1", model="gemini-x")
    chain(g)[0]("p", PICS)
    assert sent[0][0] == "https://us-central1-aiplatform.googleapis.com/v1/projects/mine/locations/us-central1/publishers/google/models/gemini-x:generateContent"


def test_claude_has_what_is_left_of_the_wait_less_a_second():
    clock = Clock()

    def slow_post(url, headers, body, timeout):
        clock.now += 30
        raise TimeoutError

    g = GeminiVertex(post=slow_post, credentials=lambda: ("p", lambda: "t"))
    c, claude_calls = chain(g, wait=100.0, clock=clock)
    c("p", PICS)
    assert claude_calls == [pytest.approx(69.0)]


def test_a_short_wait_gives_gemini_all_of_it():
    g, sent = vertex()
    chain(g, wait=10.0)[0]("p", PICS)
    assert sent[0][3] == 10.0


def test_both_failing_raises_what_claude_raised():
    g, _ = vertex(status=500, data={})
    c, _ = chain(g, claude_raises=RuntimeError("claude down"))
    with pytest.raises(RuntimeError, match="claude down"):
        c("p", PICS)


def test_a_rejected_gemini_answer_goes_to_claude_and_claude_is_the_last_word():
    g, _ = vertex()

    def accept(text):
        if text == "gemini says":
            raise RejectedAnswer("not a design")
        raise AssertionError("claude's text is never judged here")

    c, claude_calls = chain(g)
    assert c("p", PICS, accept=accept) == "claude says" and len(claude_calls) == 1


def test_an_accepted_gemini_answer_is_kept():
    g, _ = vertex()
    c, claude_calls = chain(g)
    assert c("p", PICS, accept=lambda t: None) == "gemini says" and claude_calls == []


def test_a_miss_sends_calls_straight_to_claude_for_30_s_then_doubles_then_recovers():
    clock = Clock()
    g, sent = vertex(status=503, data={})
    c, claude_calls = chain(g, clock=clock)
    c("p", PICS)
    assert len(sent) == 1
    clock.now += 29
    c("p", PICS)
    assert len(sent) == 1 and len(claude_calls) == 2
    clock.now += 2
    c("p", PICS)
    assert len(sent) == 2
    clock.now += 59
    c("p", PICS)
    assert len(sent) == 2
    clock.now += 2
    g.post = lambda *a: (200, gemini_ok())
    assert c("p", PICS) == "gemini says"
    assert c._health.misses == 0


def test_the_cool_down_doubles_per_miss_and_caps_at_five_minutes():
    clock = Clock()
    health = VertexHealth(clock)
    lengths = []
    for _ in range(8):
        health.missed()
        lengths.append(health.open_until - clock.now)
        clock.now = health.open_until
    assert lengths == [30.0, 60.0, 120.0, 240.0, 300.0, 300.0, 300.0, 300.0]


def test_a_refusal_about_one_request_does_not_start_a_cool_down():
    g, sent = vertex(data={"candidates": [{"finishReason": "SAFETY"}]})
    c, _ = chain(g)
    c("p", PICS)
    c("p", PICS)
    assert len(sent) == 2


def test_when_claude_fails_while_gemini_is_cooling_down_gemini_is_tried():
    clock = Clock()
    g, sent = vertex(status=500, data={})
    c, _ = chain(g, clock=clock, claude_raises=RuntimeError("busy"))
    with pytest.raises(RuntimeError):
        c("p", PICS)
    g.post = lambda *a: (200, gemini_ok("late gemini"))
    assert c("p", PICS) == "late gemini"


def test_without_claude_credentials_gemini_answers_alone():
    g, _ = vertex()
    assert GeminiThenClaude(g, None)("p", PICS, accept=lambda t: 1 / 0) == "gemini says"
    g, _ = vertex(status=500, data={})
    with pytest.raises(GeminiMiss):
        GeminiThenClaude(g, None)("p", PICS)


def test_without_a_gemini_model_claude_answers_alone():
    calls = []
    c = GeminiThenClaude(None, lambda p, pics, t: calls.append(t) or "claude only")
    assert c("p", PICS) == "claude only" and calls == [pytest.approx(119.0)]
