"""The live frame sampler (docs/flows/trust-safety.md §5): a frame every 10 s to the gate, an unsafe one or a silent gate
cuts the channel, the last three scored frames are kept. Time is a fake clock: nothing here waits."""

import asyncio
import shutil
import subprocess

import httpx
import pytest

from live.frames import FRAME_UNREADABLE, GATE_UNREACHABLE, UNSAFE_FRAME, FrameSampler, GateUnavailable, StopFailed
from live.gate import GateClient
from live.grab import FrameGrabber

STREAM = "6f1c1d52-8f0e-4a39-9d2b-1f7e2b0c5a11"
PREFIX = "apparule/test"


class World:
    """One stream's surroundings, in the order things happen to it."""

    def __init__(self, store, frames, answers):
        self.store, self.frames, self.answers = store, list(frames), list(answers)
        self.now = 0.0
        self.events: list[str] = []
        self.published: list[dict] = []
        self.scored: list[bytes] = []
        self.stamps = iter(range(1, 1000))

    def stamp(self) -> int:
        return next(self.stamps)

    async def grab(self):
        self.events.append("grab")
        return self.frames.pop(0) if self.frames else b"last"

    async def check(self, frame: bytes) -> dict:
        self.events.append("score")
        answer = self.answers.pop(0)
        if isinstance(answer, Exception):
            self.now += 20  # a gate that does not answer holds the call
            raise answer
        self.scored.append(frame)
        return answer

    async def stop(self):
        self.events.append("stop")

    async def publish(self, data: dict):
        self.events.append("publish")
        self.published.append(data)

    async def sleep(self, seconds: float):
        self.now += seconds

    def sampler(self, **over) -> FrameSampler:
        return FrameSampler(
            STREAM,
            grab=self.grab,
            check=self.check,
            stop_channel=self.stop,
            publish_state=self.publish,
            store=self.store,
            prefix=PREFIX,
            clock=lambda: self.now,
            sleep=self.sleep,
            stamp=self.stamp,
            **over,
        )


def allowed(n: int = 0) -> dict:
    return {"outcome": "allowed", "decision_id": f"00000000-0000-4000-8000-{n:012d}", "gate_kind": "live_frame"}


def unsafe(n: int) -> dict:
    return {"outcome": "refused_unsafe", "reason": "nudity_sexual", "decision_id": f"00000000-0000-4000-8000-{n:012d}", "gate_kind": "live_frame"}


async def test_an_unsafe_frame_stops_the_channel_before_the_next_frame_is_scored(store, contract):
    world = World(store, [b"f1", b"f2", b"f3", b"f4"], [allowed(1), unsafe(2), unsafe(3)])
    reason = await asyncio.wait_for(world.sampler().run(), 5)
    assert reason == UNSAFE_FRAME
    # The third frame is never taken, let alone scored: the channel is stopped, then the record changes.
    assert world.events == ["grab", "score", "grab", "score", "stop", "publish"]
    assert world.scored == [b"f1", b"f2"]
    [cut] = world.published
    assert (cut["state"], cut["reason"], cut["frame_decision_id"]) == ("cut", UNSAFE_FRAME, unsafe(2)["decision_id"])
    contract.validate_data("apparule.live.state", cut)


async def test_a_frame_is_taken_every_ten_seconds_whatever_scoring_took(store):
    world = World(store, [b"f1", b"f2", b"f3"], [allowed(1), allowed(2), unsafe(3)])
    times = []
    grab = world.grab

    async def timed():
        times.append(world.now)
        return await grab()

    world.grab = timed
    await world.sampler().run()
    assert times == [0.0, 10.0, 20.0]


async def test_a_gate_silent_for_sixty_seconds_cuts_the_stream(store, contract):
    world = World(store, [b"f1"] * 6, [allowed(1)] + [GateUnavailable("down")] * 5)
    reason = await asyncio.wait_for(world.sampler().run(), 5)
    assert reason == GATE_UNREACHABLE
    # One answer, then no answer: the cut comes when 60 s have passed since it, never sooner.
    assert world.events[-2:] == ["stop", "publish"]
    [cut] = world.published
    assert (cut["reason"], "frame_decision_id" in cut) == (GATE_UNREACHABLE, False)
    contract.validate_data("apparule.live.state", cut)
    assert world.now >= 60  # judged on the sampler's own clock


async def test_a_gate_that_answers_again_within_sixty_seconds_keeps_the_stream(store):
    world = World(store, [b"f"] * 4, [GateUnavailable("slow"), allowed(2), allowed(3), unsafe(4)])
    assert await world.sampler().run() == UNSAFE_FRAME  # only the unsafe frame ends it, not the one missed answer
    assert world.scored == [b"f", b"f", b"f"]


async def test_a_picture_that_cannot_be_read_for_sixty_seconds_cuts_the_stream(store, contract):
    # A protected or unreadable address gives no frame at all; with nothing judged the stream must not stay on air.
    world = World(store, [None] * 30, [unsafe(1)])
    sampler = world.sampler()
    reason = await asyncio.wait_for(sampler.run(), 5)
    assert reason == FRAME_UNREADABLE  # the host's picture, not our outage: a normal cut
    assert world.now >= 60 and world.now < 80
    assert world.events[-2:] == ["stop", "publish"]
    assert (sampler.judged, sampler.grab_failures, sampler.gate_failures) == (0, 7, 0)
    assert world.scored == []
    contract.validate_data("apparule.live.state", world.published[0])


async def test_one_gate_failure_in_an_unreadable_stretch_makes_the_silence_ours(store):
    world = World(store, [None, None, b"f"] + [None] * 30, [GateUnavailable("down")])
    sampler = world.sampler()
    assert await asyncio.wait_for(sampler.run(), 5) == GATE_UNREACHABLE
    assert (sampler.judged, sampler.gate_failures) == (0, 1) and sampler.grab_failures > 2


async def test_a_judged_frame_ends_the_stretch_so_an_old_gate_failure_does_not_excuse_an_unreadable_picture(store):
    world = World(store, [b"f", b"f"] + [None] * 30, [GateUnavailable("down"), allowed(1)])
    sampler = world.sampler()
    assert await asyncio.wait_for(sampler.run(), 5) == FRAME_UNREADABLE
    assert sampler.gate_failures == 1


async def test_a_picture_missing_for_less_than_sixty_seconds_does_not_cut(store):
    world = World(store, [None] * 3 + [b"f"], [unsafe(1)])
    sampler = world.sampler()
    assert await asyncio.wait_for(sampler.run(), 5) == UNSAFE_FRAME
    assert sampler.grab_failures == 3


async def test_the_last_three_scored_frames_are_kept_and_older_ones_dropped(store):
    world = World(store, [b"f1", b"f2", b"f3", b"f4", b"f5"], [allowed(i) for i in range(1, 5)] + [unsafe(5)])
    sampler = world.sampler()
    await sampler.run()
    kept = sorted(store.objects)
    assert kept == [sampler.frame_key(3), sampler.frame_key(4), sampler.frame_key(5)]
    assert [store.objects[k] for k in kept] == [b"f3", b"f4", b"f5"]  # the unsafe frame is evidence too
    assert all(k.startswith(f"{PREFIX}/live/{STREAM}/frames/") and k.endswith(".jpg") for k in kept)
    assert store.types[kept[0]] == "image/jpeg"


async def test_a_channel_that_will_not_stop_publishes_no_cut(store):
    world = World(store, [b"f"], [unsafe(1)])

    async def broken():
        world.events.append("stop")
        raise RuntimeError("provider down")

    world.stop = broken
    with pytest.raises(StopFailed):
        await asyncio.wait_for(world.sampler().run(), 5)
    assert world.published == [] and world.events.count("stop") == 3


# ── the call to api/moderation ──────────────────────────────────────────

BASE = "https://apparule-api-moderation.example.run.app"


def gate_transport(calls, answer):
    def handle(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        return answer

    return httpx.MockTransport(handle)


VERDICT = {
    "decision_id": "00000000-0000-4000-8000-000000000001",
    "outcome": "allowed",
    "reason": None,
    "message": None,
    "gate_kind": "live_frame",
    "checks": ["safety"],
    "model_version": "m1",
    "policy_version": "p1",
    "index": None,
    "items": [
        {"index": 0, "media": "image", "frames": 1, "outcome": "allowed", "fashion_score": None, "unsafe_scores": {"nudity_sexual": 0.0, "gore_violence": 0.0, "hate_symbols": 0.0}}
    ],
}


async def test_a_frame_goes_to_the_gate_as_a_live_frame_with_an_id_token_on_cloud_run(contract):
    calls, audiences = [], []

    def token(audience):
        audiences.append(audience)
        return "tok"

    client = GateClient(BASE + "/", True, contract=contract, token=token, transport=gate_transport(calls, httpx.Response(200, json=VERDICT)))
    assert (await client.check(b"\xff\xd8jpeg"))["outcome"] == "allowed"
    [request] = calls
    assert (request.method, str(request.url)) == ("POST", BASE + "/v1/moderate")
    assert request.headers["authorization"] == "Bearer tok" and audiences == [BASE]
    body = request.read()
    assert b'name="kind"' in body and b"live_frame" in body and b'name="items"' in body and b"\xff\xd8jpeg" in body


@pytest.mark.parametrize("answer", [httpx.Response(503, json={"error": {"code": "busy"}}), httpx.Response(200, json={"outcome": "allowed"}), httpx.Response(200, text="<html>")])
async def test_anything_but_a_verdict_is_the_gate_being_unavailable(contract, answer):
    client = GateClient(BASE, False, contract=contract, transport=gate_transport([], answer))
    with pytest.raises(GateUnavailable):
        await client.check(b"jpeg")


async def test_an_unreachable_gate_and_an_unset_address_are_unavailable(contract):
    def refuse(request):
        raise httpx.ConnectError("down")

    with pytest.raises(GateUnavailable):
        await GateClient(BASE, False, contract=contract, transport=httpx.MockTransport(refuse)).check(b"jpeg")
    with pytest.raises(GateUnavailable):
        await GateClient("", False, contract=contract).check(b"jpeg")


# ── the picture from the output ─────────────────────────────────────────


@pytest.mark.skipif(shutil.which("ffmpeg") is None, reason="ffmpeg is not installed")
async def test_the_grabber_returns_a_jpeg_from_a_playable_output_and_none_from_a_dead_one(tmp_path):
    source = tmp_path / "out.mp4"
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "lavfi", "-i", "testsrc2=size=160x120:rate=10:duration=1", "-pix_fmt", "yuv420p", str(source)], check=True)
    frame = await FrameGrabber(str(source)).grab()
    assert frame is not None and frame[:2] == b"\xff\xd8"
    assert await FrameGrabber(str(tmp_path / "missing.m3u8")).grab() is None


async def test_a_window_ends_the_run_without_a_cut_and_the_next_window_keeps_the_order_of_frames(store):
    first = World(store, [b"a1", b"a2", b"a3"], [allowed(1), allowed(2), allowed(3)])
    assert await first.sampler(window_seconds=25).run() is None  # frames at 0, 10 and 20 s
    assert first.events.count("stop") == 0 and first.published == []
    # The next window starts later, so its frames sort after the first window's, never over them.
    second = World(store, [b"b1", b"b2"], [allowed(4), allowed(5)])
    second.stamps = iter(range(100, 1000))
    await second.sampler(window_seconds=15).run()
    kept = sorted(store.objects)
    assert kept[-1].endswith("0000000000101.jpg") and store.objects[kept[-1]] == b"b2"
    assert [store.objects[k] for k in kept[-2:]] == [b"b1", b"b2"] and all(store.objects[k].startswith(b"a") for k in kept[:-2])
