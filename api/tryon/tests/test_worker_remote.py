"""The Cloud Run job path: the job client, the garment, body and fit fronts in this process, and the job entry point."""

from __future__ import annotations

import importlib.util
import json
import os
import sys
import threading
import urllib.error
import urllib.request

import pytest

if importlib.util.find_spec("jsonschema") is None and os.environ.get("WORKER_SITE"):
    sys.path.append(os.environ["WORKER_SITE"])
pytest.importorskip("jsonschema")

from worker import gpu_job, health  # noqa: E402
from worker.blobs import LocalBlobs  # noqa: E402
from worker.caller import oidc_authorizer
from worker.cloudrun import Execution, RunJobs  # noqa: E402
from worker.config import Config, ConfigError  # noqa: E402
from worker.handler import OUTPUTS  # noqa: E402
from worker.remote import FIT_WINDOW, FitFront, RemoteBody, RemoteGarments, fit_hash, jobs_root  # noqa: E402
from worker.runner import StageError  # noqa: E402

PREFIX = "apparule/stg"
ENV = {"KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": PREFIX}
JOB_ID = "11111111-1111-4111-8111-111111111111"
GLB = f"{PREFIX}/media/garment3d/post1/{JOB_ID}.glb"
M = {"height": 170, "bust": 90, "waist": 70, "hips": 96}


class Reply:
    def __init__(self, body: dict, status: int = 200):
        self._body, self.status_code, self.text = body, status, json.dumps(body)

    def json(self) -> dict:
        return self._body


class FakeSession:
    def __init__(self, *states: dict, start: dict | None = None, start_status: int = 200, listed: list[dict] | None = None, list_status: int = 200, list_flaky: int = 0):
        self.calls: list[tuple[str, str, dict | None]] = []
        self._states, self._start, self._start_status = list(states), start, start_status
        self.listed, self.list_status, self.list_flaky = listed or [], list_status, list_flaky

    def request(self, method, url, json=None, timeout=None):  # noqa: A002
        self.calls.append((method, url, json))
        if "/executions?" in url:
            if self.list_flaky > 0:
                self.list_flaky -= 1
                return Reply({}, 500)
            return Reply({"executions": self.listed}, self.list_status)
        if url.endswith(":run"):
            body = self._start if self._start is not None else {"metadata": {"name": "projects/p/locations/r/jobs/j/executions/e1"}}
            return Reply(body, self._start_status)
        if url.endswith(":cancel"):
            return Reply({})
        return Reply(self._states.pop(0) if len(self._states) > 1 else self._states[0])


def jobs_with(session) -> RunJobs:
    return RunJobs("p", "r", session, poll=0, sleep=lambda s: None)


# -- the job client


def test_a_job_is_started_with_environment_overrides_only():
    session = FakeSession({})
    execution = jobs_with(session).start("tryon-drape", {"B": "2", "A": "1"}, 2700)
    method, url, body = run_calls(session)[0]
    assert (method, url) == ("POST", "https://run.googleapis.com/v2/projects/p/locations/r/jobs/tryon-drape:run")
    assert body == {"overrides": {"containerOverrides": [{"env": [{"name": "A", "value": "1"}, {"name": "B", "value": "2"}]}], "taskCount": 1, "timeout": "2700s"}}
    assert execution == Execution("projects/p/locations/r/jobs/j/executions/e1") and execution.short == "e1"


def running_execution(name: str, env: dict, **extra) -> dict:
    return {"name": f"projects/p/locations/r/jobs/j/executions/{name}", "template": {"containers": [{"env": [{"name": k, "value": v} for k, v in env.items()]}]}, **extra}


def run_calls(session) -> list:
    return [c for c in session.calls if c[1].endswith(":run")]


def test_a_request_already_running_is_joined_not_started_again():
    env = {"TRYON_JOB_REQUEST": "a/request.json"}
    session = FakeSession({}, listed=[running_execution("old", {"TRYON_JOB_REQUEST": "b/request.json"}), running_execution("live", env)])
    execution = jobs_with(session).start("j", env, 60)
    assert execution.short == "live" and execution.adopted and not run_calls(session)


def test_an_ended_or_another_requests_execution_does_not_block_a_start():
    env = {"TRYON_JOB_REQUEST": "a/request.json"}
    ended = running_execution("cut", env, completionTime="t")
    other_window = running_execution("w1", {**env, "TRYON_FIT_WINDOW": "1"})
    session = FakeSession({}, listed=[ended, other_window])
    execution = jobs_with(session).start("j", {**env, "TRYON_FIT_WINDOW": "2"}, 60)
    assert execution.short == "e1" and not execution.adopted and len(run_calls(session)) == 1


def test_an_execution_cancelled_before_it_started_is_not_joined_and_reads_as_ended():
    """Cloud Run leaves such an execution with no completionTime (zc55f): it must not be joined, nor waited on until the limit."""
    env = {"TRYON_JOB_REQUEST": "a/request.json"}
    never_started = running_execution("zc55f", env, cancelledCount=1, conditions=[{"type": "Completed", "state": "CONDITION_FAILED", "message": "Cancelled by user."}])
    session = FakeSession(never_started, listed=[never_started])
    jobs = jobs_with(session)
    assert jobs.state(Execution(never_started["name"])) == "failed"
    assert jobs.start("j", env, 60).short == "e1" and len(run_calls(session)) == 1


def test_two_starts_at_once_for_one_request_make_one_execution():
    """The list lags a start by a moment; this process must still not launch twice (a rebalance handed one record to two handlers)."""
    session = FakeSession({})
    jobs = jobs_with(session)
    env = {"TRYON_JOB_REQUEST": "a/request.json"}
    found: list = []
    threads = [threading.Thread(target=lambda: found.append(jobs.start("j", env, 60))) for _ in range(2)]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    assert len(found) == 2 and len(run_calls(session)) == 1


def test_a_list_the_account_may_not_read_never_starts_blind():
    session = FakeSession({}, list_status=403)
    with pytest.raises(StageError, match="Listing"):
        jobs_with(session).start("j", {"TRYON_JOB_REQUEST": "a"}, 60)
    assert not run_calls(session)


def test_a_server_error_on_the_list_is_tried_again_then_skipped_so_the_garment_still_draws():
    # Staging 17 Dec: "Listing the apparule-tryon-drape job executions failed (HTTP 500)" failed four garments for one odd answer from the admin API.
    session = FakeSession({}, list_flaky=2)
    execution = jobs_with(session).start("j", {"TRYON_JOB_REQUEST": "a"}, 60)
    assert execution.short == "e1" and len(run_calls(session)) == 1
    stuck = FakeSession({}, list_flaky=99)
    with pytest.raises(StageError, match="HTTP 500"):
        jobs_with(stuck).start("j", {"TRYON_JOB_REQUEST": "a"}, 60)
    assert not run_calls(stuck)


def test_an_older_page_of_the_list_that_fails_is_ignored_and_the_first_page_still_finds_a_running_job():
    # Staging 17 Dec: page 3 of 225 executions answered 500 every time; the newest page is the one that matters.
    running = {"name": "projects/p/locations/r/jobs/j/executions/live", "template": {"containers": [{"env": [{"name": "TRYON_JOB_REQUEST", "value": "a"}]}]}}

    class Paged(FakeSession):
        def request(self, method, url, json=None, timeout=None):  # noqa: A002
            if "/executions?" in url and "pageToken=older" in url:
                self.calls.append((method, url, json))
                return Reply({}, 500)
            reply = super().request(method, url, json, timeout)
            if "/executions?" in url:
                reply._body = {**reply._body, "nextPageToken": "older"}
            return reply

    found = jobs_with(Paged({}, listed=[running])).start("j", {"TRYON_JOB_REQUEST": "a"}, 60)
    assert found.short == "live"
    none = Paged({}, listed=[])
    assert jobs_with(none).start("j", {"TRYON_JOB_REQUEST": "a"}, 60).short == "e1" and len(run_calls(none)) == 1


def test_a_refused_start_is_a_stage_error_with_the_status():
    with pytest.raises(StageError, match="HTTP 403"):
        jobs_with(FakeSession(start={}, start_status=403)).start("j", {}, 60)
    with pytest.raises(StageError, match="without an execution"):
        jobs_with(FakeSession(start={"metadata": {}})).start("j", {}, 60)


def test_wait_returns_when_the_execution_succeeds_and_survives_a_bad_read():
    session = FakeSession({}, {"completionTime": "t", "succeededCount": 1})
    jobs_with(session).wait(Execution("projects/p/locations/r/jobs/j/executions/e1"), 60)
    assert [c[0] for c in session.calls] == ["GET", "GET"]


def test_wait_raises_for_a_failed_execution_and_stops_a_late_one():
    execution = Execution("projects/p/locations/r/jobs/j/executions/e1")
    with pytest.raises(StageError, match="failed"):
        jobs_with(FakeSession({"completionTime": "t", "failedCount": 1})).wait(execution, 60)
    late = FakeSession({})
    with pytest.raises(StageError, match="timed out"):
        jobs_with(late).wait(execution, 0)
    assert late.calls[-1][1].endswith("e1:cancel")


def test_wait_stops_the_execution_when_cancelled():
    cancelled = threading.Event()
    cancelled.set()
    session = FakeSession({})
    with pytest.raises(StageError, match="cancelled"):
        jobs_with(session).wait(Execution("projects/p/locations/r/jobs/j/executions/e1"), 60, cancelled)
    assert session.calls[-1][1].endswith(":cancel")


def test_wait_leaves_the_execution_running_when_the_worker_is_retired():
    """N348: a retired worker (SIGTERM) used to cancel the drape; another worker can join it, so it keeps running."""
    leaving = threading.Event()
    leaving.set()
    session = FakeSession({})
    with pytest.raises(StageError, match="keeps running"):
        jobs_with(session).wait(Execution("projects/p/locations/r/jobs/j/executions/e1"), 60, None, leaving)
    assert not any(str(call[1]).endswith(":cancel") for call in session.calls)


def test_a_retired_worker_does_not_start_a_joined_drape_again():
    leaving = threading.Event()
    jobs = FakeJobs(adopted=True)
    jobs.wait = lambda execution, limit, cancelled=None, leaving=None: (_ for _ in ()).throw(StageError("The worker left; the job keeps running"))
    leaving.set()
    from worker.remote import run_to_end

    with pytest.raises(StageError):
        run_to_end(jobs, "j", {}, 60, 120, None, None, leaving)
    assert len(jobs.started) == 1


# -- the garment: this process reads the design, the job drapes


class FakeJobs:
    """Stands in for RunJobs: `start` runs `work` (what the job process would write) and `wait` ends or fails."""

    def __init__(self, work=None, fail: str | None = None, adopted: bool = False):
        self.started: list[tuple[str, dict, float]] = []
        self._work, self._fail, self._adopted = work, fail, adopted
        self.waited = 0

    def start(self, job, env, timeout):
        self.started.append((job, env, timeout))
        if self._work:
            self._work(env)
        return Execution("projects/p/locations/r/jobs/j/executions/e1", adopted=self._adopted and len(self.started) == 1)

    def wait(self, execution, limit, cancelled=None, leaving=None):
        self.waited += 1
        if self._fail and not (self._adopted and self.waited > 1):
            raise StageError(self._fail)


def drape_work(blobs: LocalBlobs, status: str = "ready"):
    def work(env):
        base = env["TRYON_JOB_REQUEST"].rsplit("/", 1)[0]
        if status == "ready":
            for suffix in OUTPUTS:
                blobs.put(f"{base}/out/{JOB_ID}.{suffix}", f"{suffix}-bytes".encode(), "application/octet-stream")
            blobs.put(f"{base}/result.json", json.dumps({"status": "ready", "wearer": "female", "base_colour": "#336699"}).encode(), "application/json")
        else:
            blobs.put(f"{base}/result.json", json.dumps({"status": "failed", "reason": "StageError: The cloth drape blew up"}).encode(), "application/json")

    return work


READING = {"design": {"settings": {"meta.upper": "Shirt"}}, "wearer": "female", "base_colour": "#336699", "summary": "a shirt"}


def garments(tmp_path, jobs, reader=None):
    blobs = LocalBlobs(tmp_path / "bucket")
    reader = reader or (lambda images, hint, title=None, **_: READING)
    return blobs, RemoteGarments(blobs, jobs, reader, PREFIX, "tryon-drape", 2700)


def test_a_drape_goes_to_the_job_and_its_files_come_back(tmp_path):
    blobs = LocalBlobs(tmp_path / "bucket")
    jobs = FakeJobs(drape_work(blobs))
    _, remote = garments(tmp_path, jobs)
    remote._blobs = blobs
    out = tmp_path / "out"
    result = remote.process({"job_id": JOB_ID, "wearer_hint": "female"}, [], out)
    assert result == {"job_id": JOB_ID, "status": "ready", "wearer": "female", "base_colour": "#336699", "reason": ""}
    assert sorted(p.name for p in out.iterdir()) == sorted(f"{JOB_ID}.{s}" for s in OUTPUTS)
    [(job, env, limit)] = jobs.started
    request_key = f"{jobs_root(PREFIX)}/{JOB_ID}/request.json"
    assert (job, env, limit) == ("tryon-drape", {"TRYON_JOB_REQUEST": request_key}, 2700)
    assert json.loads(blobs.get(request_key))["reading"] == READING


def test_a_redelivered_garment_is_not_draped_twice(tmp_path):
    blobs = LocalBlobs(tmp_path / "bucket")
    jobs = FakeJobs(drape_work(blobs))
    _, remote = garments(tmp_path, jobs)
    remote._blobs = blobs
    remote.process({"job_id": JOB_ID}, [], tmp_path / "a")
    again = remote.process({"job_id": JOB_ID}, [], tmp_path / "b")
    assert again["status"] == "ready" and len(jobs.started) == 1


def test_a_joined_execution_that_its_owner_cut_is_started_once_more(tmp_path):
    blobs = LocalBlobs(tmp_path / "bucket")
    jobs = FakeJobs(drape_work(blobs), fail="The job execution failed", adopted=True)
    _, remote = garments(tmp_path, jobs)
    remote._blobs = blobs
    assert remote.process({"job_id": JOB_ID}, [], tmp_path / "a")["status"] == "ready"
    assert len(jobs.started) == 2


def test_a_started_execution_that_fails_is_not_started_again(tmp_path):
    jobs = FakeJobs(fail="The job execution failed")
    _, remote = garments(tmp_path, jobs)
    assert remote.process({"job_id": JOB_ID}, [], tmp_path / "a")["status"] == "failed" and len(jobs.started) == 1


def test_a_failed_drape_answers_the_jobs_reason(tmp_path):
    blobs = LocalBlobs(tmp_path / "bucket")
    _, remote = garments(tmp_path, FakeJobs(drape_work(blobs, "failed")))
    remote._blobs = blobs
    assert remote.process({"job_id": JOB_ID}, [], tmp_path / "o") == {"job_id": JOB_ID, "status": "failed", "reason": "StageError: The cloth drape blew up"}


def test_a_failed_execution_and_an_unreadable_picture_answer_typed_reasons(tmp_path):
    _, remote = garments(tmp_path, FakeJobs(fail="The job execution failed"))
    assert remote.process({"job_id": JOB_ID}, [], tmp_path / "o")["reason"] == "StageError: The job execution failed"
    _, silent = garments(tmp_path / "x", FakeJobs())
    assert silent.process({"job_id": JOB_ID}, [], tmp_path / "o")["reason"].startswith("StageError: The garment job ended without an answer")

    class DesignError(ValueError):
        pass

    def reader(images, hint, title=None, **_):
        raise DesignError("No garment found in the picture.")

    blobs, unreadable = garments(tmp_path / "y", FakeJobs(), reader)
    result = unreadable.process({"job_id": JOB_ID}, [], tmp_path / "o")
    assert result["reason"] == "DesignError: No garment found in the picture." and not blobs.exists(f"{jobs_root(PREFIX)}/{JOB_ID}/request.json")


# -- the body portrait


def test_a_body_portrait_is_drawn_by_the_job_once(tmp_path):
    blobs = LocalBlobs(tmp_path / "bucket")

    def work(env):
        blobs.put(env["TRYON_JOB_REQUEST"].replace("body-request.json", "body.jpg"), b"\xff\xd8jpeg", "image/jpeg")

    jobs = FakeJobs(work)
    body = RemoteBody(blobs, jobs, PREFIX, "tryon-body", 420)
    job = {"job_id": JOB_ID, "measures": M, "look": {"sex": "female"}, "wearer": "female"}
    assert body(job) == b"\xff\xd8jpeg" and body(job) == b"\xff\xd8jpeg"
    [(name, env, limit)] = jobs.started
    assert name == "tryon-body" and env["TRYON_JOB_KIND"] == "body" and limit == 420
    assert json.loads(blobs.get(f"{jobs_root(PREFIX)}/{JOB_ID}/body-request.json")) == {"job_id": JOB_ID, "measures": M, "look": {"sex": "female"}}


def test_a_body_the_job_could_not_draw_raises_a_stage_error(tmp_path):
    blobs = LocalBlobs(tmp_path / "bucket")
    body = RemoteBody(blobs, FakeJobs(), PREFIX, "tryon-body", 60)
    with pytest.raises(StageError):
        body({"job_id": JOB_ID, "measures": M, "look": {}})


# -- POST /v1/fit


class Clock:
    def __init__(self, t: float = 1_000_000.0):
        self.t = t

    def __call__(self) -> float:
        return self.t


def fit_front(tmp_path, per_minute: int = 30):
    blobs = LocalBlobs(tmp_path / "bucket")
    jobs = FakeJobs()
    clock = Clock()
    config = Config.from_env({**ENV, "TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "r", "TRYON_BODY_JOB": "tryon-body", "TRYON_FIT_PER_MINUTE": str(per_minute)})
    blobs.put(f"{PREFIX}/media/garment3d/post1/{JOB_ID}.cloth.npz", b"npz", "application/octet-stream")
    return blobs, jobs, clock, FitFront(blobs, jobs, config, clock)


def fit_request(**over) -> dict:
    return {"post_id": "post1", "garment_glb_key": GLB, "wearer": "female", "measures": M, "measures_hash": "h1"} | over


DIGEST = fit_hash(M, "female")
FIT_KEY = f"{PREFIX}/media/garment3d/fit/post1/{JOB_ID}-{DIGEST}.glb"
FIT_BASE = f"{jobs_root(PREFIX)}/fit/post1/{JOB_ID}-{DIGEST}"


def test_a_fit_starts_the_job_once_and_answers_processing(tmp_path):
    blobs, jobs, clock, front = fit_front(tmp_path)
    assert front.fit(fit_request()) == (202, {"status": "processing"})
    assert front.fit(fit_request()) == (202, {"status": "processing"})
    [(name, env, _)] = jobs.started
    assert name == "tryon-body" and env["TRYON_JOB_KIND"] == "fit" and env["TRYON_FIT_WINDOW"] == str(int(clock.t // FIT_WINDOW))
    assert json.loads(blobs.get(env["TRYON_JOB_REQUEST"]))["measures_hash"] == DIGEST


def test_a_finished_fit_is_answered_ready_with_the_key_the_api_signs(tmp_path):
    blobs, jobs, _, front = fit_front(tmp_path)
    blobs.put(FIT_KEY, b"glb", "model/gltf-binary")
    assert front.fit(fit_request()) == (200, {"status": "ready", "glb_key": FIT_KEY}) and jobs.started == []


def test_a_fit_that_cannot_be_made_is_refused_or_answered_failed(tmp_path):
    blobs, jobs, clock, front = fit_front(tmp_path)
    assert front.fit(fit_request(post_id="../x"))[0] == 422
    assert front.fit(fit_request(garment_glb_key="other/media/x/job.glb"))[0] == 422
    assert front.fit(fit_request(measures={"height": 1}))[0] == 422
    assert front.fit(fit_request(garment_glb_key=f"{PREFIX}/media/garment3d/post1/nope.glb")) == (422, {"status": "failed", "reason": "no draped garment for this post"})
    front.fit(fit_request())
    window = int(clock.t // FIT_WINDOW)
    blobs.put(f"{FIT_BASE}.failed-{window}.json", json.dumps({"reason": "bad measures"}).encode(), "application/json")
    assert front.fit(fit_request()) == (422, {"status": "failed", "reason": "bad measures"})
    assert len(jobs.started) == 1


def test_a_window_with_no_answer_starts_the_fit_again(tmp_path):
    _, jobs, clock, front = fit_front(tmp_path)
    front.fit(fit_request())
    clock.t += FIT_WINDOW
    front.fit(fit_request())
    assert len(jobs.started) == 2


def test_fits_are_limited_per_minute(tmp_path):
    _, jobs, _, front = fit_front(tmp_path, per_minute=2)
    assert [front.fit(fit_request(measures={**M, "height": 150 + i}))[0] for i in range(3)] == [202, 202, 503]
    assert len(jobs.started) == 2


def test_the_health_server_serves_fit_only_when_given_one(tmp_path):
    def post(server, body: bytes):
        req = urllib.request.Request(f"http://127.0.0.1:{server.server_address[1]}/v1/fit", body, {"content-type": "application/json"})
        try:
            with urllib.request.urlopen(req) as resp:
                return resp.status, json.load(resp)
        except urllib.error.HTTPError as err:
            return err.code, json.load(err)

    served = health.serve(0, lambda: True, lambda req: (202, {"status": "processing", "post": req["post_id"]}), lambda header: True)
    plain = health.serve(0, lambda: True)
    try:
        assert post(served, b'{"post_id": "p"}') == (202, {"status": "processing", "post": "p"})
        assert post(served, b"{")[0] == 400
        assert post(plain, b"{}")[0] == 404
    finally:
        served.shutdown()
        plain.shutdown()


# -- config and the job entry point


def test_jobs_need_a_project_and_a_region():
    with pytest.raises(ConfigError, match="TRYON_JOBS_PROJECT"):
        Config.from_env({**ENV, "TRYON_BODY_JOB": "tryon-body"})
    config = Config.from_env({**ENV, "TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "us-central1", "TRYON_DRAPE_JOB": "d", "TRYON_BODY_JOB": "b"})
    assert (config.jobs.drape, config.jobs.body, config.jobs.drape_timeout, config.jobs.fit_per_minute) == ("d", "b", 2700.0, 30)
    assert not Config.from_env(ENV).jobs.drape
    split = {"TRYON_JOBS_PROJECT": "p", "TRYON_JOBS_REGION": "us-central1", "TRYON_DRAPE_JOB": "d", "TRYON_DRAPE_JOBS_PROJECT": "q", "TRYON_DRAPE_JOBS_REGION": "europe-west4"}
    apart = Config.from_env({**ENV, **split})
    assert (apart.jobs.drape_project, apart.jobs.drape_region, apart.jobs.project, apart.jobs.region) == ("q", "europe-west4", "p", "us-central1")


def test_a_job_process_needs_no_kafka():
    config = Config.from_env({"STORAGE_BUCKET": "b", "STORAGE_PREFIX": PREFIX}, kafka=False)
    assert config.kafka_brokers == ""
    with pytest.raises(ConfigError, match="KAFKA_BROKERS"):
        Config.from_env({"STORAGE_BUCKET": "b", "STORAGE_PREFIX": PREFIX})


def job_env(tmp_path, key: str, kind: str = "") -> dict:
    env = {
        "STORAGE_DRIVER": "local",
        "STORAGE_LOCAL_DIR": str(tmp_path / "bucket"),
        "STORAGE_BUCKET": "b",
        "STORAGE_PREFIX": PREFIX,
        "TRYON_JOB_REQUEST": key,
        "GARMENTCODE_DIR": "/gc",
    }
    return env | ({"TRYON_JOB_KIND": kind} if kind else {})


def test_the_entry_point_needs_a_kind_and_a_request(tmp_path, capsys):
    assert gpu_job.main([], {}) == 2
    assert gpu_job.main(["drape"], {"STORAGE_BUCKET": "b"}) == 2
    assert gpu_job.main(["drape"], job_env(tmp_path, f"{jobs_root(PREFIX)}/{JOB_ID}/request.json")) == 3


def test_a_job_run_is_one_span_flushed_before_the_task_exits(tmp_path, monkeypatch):
    events = []

    class Span:
        def __init__(self, name, resource):
            self.name, self.resource = name, resource

        def __enter__(self):
            events.append(("open", self.name, self.resource))

        def __exit__(self, *exc):
            events.append(("close", self.name, self.resource))

    class Tracer:
        def trace(self, name, resource=None):
            return Span(name, resource)

        def flush(self):
            events.append(("flush",))

    import types

    trace = types.ModuleType("ddtrace.trace")
    trace.tracer = Tracer()
    monkeypatch.setitem(sys.modules, "ddtrace", types.ModuleType("ddtrace"))
    monkeypatch.setitem(sys.modules, "ddtrace.trace", trace)
    monkeypatch.setattr(gpu_job, "warp_present", lambda: False)
    blobs = LocalBlobs(tmp_path / "bucket")
    key = f"{jobs_root(PREFIX)}/{JOB_ID}/request.json"
    blobs.put(key, json.dumps({"job": {"job_id": JOB_ID}, "reading": READING}).encode(), "application/json")
    assert gpu_job.main(["drape"], job_env(tmp_path, key)) == 0
    assert events == [("open", "tryon.job", "drape"), ("close", "tryon.job", "drape"), ("flush",)]


def test_a_drape_without_the_engine_answers_failed_and_a_second_run_changes_nothing(tmp_path, monkeypatch):
    monkeypatch.setattr(gpu_job, "warp_present", lambda: False)
    blobs = LocalBlobs(tmp_path / "bucket")
    key = f"{jobs_root(PREFIX)}/{JOB_ID}/request.json"
    blobs.put(key, json.dumps({"job": {"job_id": JOB_ID}, "reading": READING}).encode(), "application/json")
    assert gpu_job.main(["drape"], job_env(tmp_path, key)) == 0
    answer = json.loads(blobs.get(f"{jobs_root(PREFIX)}/{JOB_ID}/result.json"))
    assert answer == {"status": "failed", "reason": gpu_job.NO_WARP}
    assert gpu_job.main(["drape"], job_env(tmp_path, key)) == 0


def test_a_drape_job_uploads_every_output_then_its_answer(tmp_path, monkeypatch):
    from worker import processor

    monkeypatch.setattr(gpu_job, "warp_present", lambda: True)
    seen = {}
    readers = []

    class Fake:
        def __init__(self, reader, drape, runner):
            seen["reading"] = reader([], None, title="Coach jacket")  # post3d passes the caption the way the processor does
            readers.append(reader)
            seen["stage"] = type(drape).__name__

        def process(self, job, images, out):
            out.mkdir(parents=True)
            for suffix in OUTPUTS:
                (out / f"{job['job_id']}.{suffix}").write_bytes(suffix.encode())
            return {"status": "ready", "wearer": "female", "base_colour": "#336699"}

    monkeypatch.setattr(processor, "GarmentProcessor", Fake)
    blobs = LocalBlobs(tmp_path / "bucket")
    key = f"{jobs_root(PREFIX)}/{JOB_ID}/request.json"
    blobs.put(key, json.dumps({"job": {"job_id": JOB_ID}, "reading": READING}).encode(), "application/json")
    assert gpu_job.main(["drape"], job_env(tmp_path, key)) == 0
    base = f"{jobs_root(PREFIX)}/{JOB_ID}"
    assert seen == {"reading": READING, "stage": "LocalDrapeStage"}
    # The stand-in takes whatever the real reader takes: every parameter of DesignReader, by name, binds.
    import inspect

    from worker.design import DesignReader

    real = [p for p in inspect.signature(DesignReader.__call__).parameters.values() if p.name != "self"]
    inspect.signature(readers[0]).bind(*[None] * 0, **{p.name: None for p in real})
    assert all(blobs.get(f"{base}/out/{JOB_ID}.{s}") == s.encode() for s in OUTPUTS)
    assert json.loads(blobs.get(f"{base}/result.json")) == {"status": "ready", "wearer": "female", "base_colour": "#336699"}


def test_the_job_root_holds_the_reference_bodies_and_this_machines_paths(tmp_path):
    gpu_job.prepare_root(tmp_path / "g3d", "/opt/gc")
    system = json.loads((tmp_path / "g3d" / "root" / "system.json").read_text())
    assert system["bodies_default_path"] == str(tmp_path / "g3d" / "bodies") and system["sim_configs_path"] == "/opt/gc/assets/Sim_props"
    assert sorted(p.name for p in (tmp_path / "g3d" / "bodies").iterdir()) == sorted(gpu_job.BODY_FILES)


def test_a_fit_never_trusts_the_callers_hash(tmp_path):
    blobs, jobs, _, front = fit_front(tmp_path)
    blobs.put(f"{PREFIX}/media/garment3d/fit/post1/{JOB_ID}-someone-elses.glb", b"glb", "model/gltf-binary")
    assert front.fit(fit_request(measures_hash="someone-elses")) == (202, {"status": "processing"})
    [(_, env, _)] = jobs.started
    assert json.loads(blobs.get(env["TRYON_JOB_REQUEST"]))["measures_hash"] == DIGEST
    assert front.fit(fit_request(measures_hash="other")) == (202, {"status": "processing"}) and len(jobs.started) == 1
    assert fit_hash(M, "female") != fit_hash({**M, "waist": 71}, "female") != fit_hash(M, "male")


def test_a_fit_only_reads_a_garment_of_the_post_it_names(tmp_path):
    blobs, jobs, _, front = fit_front(tmp_path)
    other = f"{PREFIX}/media/garment3d/post2/{JOB_ID}.glb"
    blobs.put(f"{PREFIX}/media/garment3d/post2/{JOB_ID}.cloth.npz", b"npz", "application/octet-stream")
    for key in (other, f"{PREFIX}/media/garment3d/post1/sub/{JOB_ID}.glb", f"{PREFIX}/media/garment3d/post1x/{JOB_ID}.glb", f"{PREFIX}/media/tryon-render/{JOB_ID}.glb"):
        assert front.fit(fit_request(garment_glb_key=key)) == (422, {"status": "failed", "reason": "bad ids"})
    assert jobs.started == []


def test_the_fit_key_names_the_garment_as_well(tmp_path):
    blobs, jobs, _, front = fit_front(tmp_path)
    second = "22222222-2222-4222-8222-222222222222"
    blobs.put(f"{PREFIX}/media/garment3d/post1/{second}.cloth.npz", b"npz", "application/octet-stream")
    blobs.put(FIT_KEY, b"glb", "model/gltf-binary")
    assert front.fit(fit_request(garment_glb_key=f"{PREFIX}/media/garment3d/post1/{second}.glb")) == (202, {"status": "processing"})


# -- the health server's input and who may call


def raw_post(server, headers: list[str], body: bytes = b"") -> int:
    import socket

    with socket.create_connection(("127.0.0.1", server.server_address[1]), timeout=5) as sock:
        sock.sendall(("POST /v1/fit HTTP/1.1\r\nHost: x\r\nAuthorization: Bearer ok\r\n" + "".join(h + "\r\n" for h in headers) + "\r\n").encode() + body)
        return int(sock.recv(64).split()[1])


def test_a_bad_content_length_is_refused_before_anything_is_read():
    server = health.serve(0, lambda: True, lambda req: (200, {}), lambda header: True)
    try:
        assert raw_post(server, []) == 400
        assert raw_post(server, ["Content-Length: abc"]) == 400
        assert raw_post(server, ["Content-Length: -5"]) == 400
        assert raw_post(server, ["Content-Length: 65537"]) == 400
        assert raw_post(server, ["Content-Length: 2"], b"{}") == 200
    finally:
        server.shutdown()


def test_a_client_that_stops_sending_is_dropped(monkeypatch):
    import socket
    import time

    monkeypatch.setattr(health, "_tracer", lambda: None)  # no trace flush to an agent that is not there
    health.SOCKET_TIMEOUT = 0.3
    server = health.serve(0, lambda: True, lambda req: (200, {}), lambda header: True)
    try:
        with socket.create_connection(("127.0.0.1", server.server_address[1]), timeout=5) as sock:
            sock.sendall(b"POST /v1/fit HTTP/1.1\r\nContent-Length: 100\r\nAuthorization: Bearer ok\r\n\r\n{")
            started = time.monotonic()
            sock.recv(256)
            assert time.monotonic() - started < 3
    finally:
        health.SOCKET_TIMEOUT = 10.0
        server.shutdown()


def test_fit_needs_a_verified_caller():
    ok = {"email": "common@p.iam.gserviceaccount.com", "email_verified": True}

    def verify(token, audience):
        if token != "good" or audience != "https://tryon.example":
            raise ValueError("bad token")
        return ok

    auth = oidc_authorizer("https://tryon.example", ["common@p.iam.gserviceaccount.com"], verify)
    assert auth("Bearer good")
    assert not auth("") and not auth("Bearer bad") and not auth("Basic good") and not auth("Bearer ")
    assert not oidc_authorizer("https://tryon.example", ["other@p.iam.gserviceaccount.com"], verify)("Bearer good")
    assert not oidc_authorizer("", ["common@p.iam.gserviceaccount.com"], verify)("Bearer good")
    assert not oidc_authorizer("https://tryon.example", [], verify)("Bearer good")
    unverified = lambda t, a: {**ok, "email_verified": False}  # noqa: E731
    assert not oidc_authorizer("https://tryon.example", ["common@p.iam.gserviceaccount.com"], unverified)("Bearer good")
    server = health.serve(0, lambda: True, lambda req: (200, {}))
    try:
        assert raw_post(server, ["Content-Length: 2"], b"{}") == 401
    finally:
        server.shutdown()


# -- scale to zero: the wake and the idle exit


def test_the_worker_leaves_only_after_a_quiet_spell_and_never_while_busy_or_held():
    import asyncio

    from worker.idle import Activity, leave_when_idle

    now = [0.0]
    activity = Activity(lambda: now[0])
    stop = asyncio.Event()

    async def run(idle_exit):
        async def tick(_):
            now[0] += 100

        await leave_when_idle(activity, idle_exit, stop, sleep=tick)

    with activity.working():
        assert activity.busy and activity.idle_for() == 0
    with activity.holding():
        assert not activity.busy and activity.idle_for() == 0
    now[0] += 10
    assert activity.idle_for() == 10
    asyncio.run(run(0))
    assert not stop.is_set()  # 0 never leaves
    asyncio.run(run(250))
    assert stop.is_set() and activity.idle_for() >= 250


def test_caught_up_means_joined_idle_and_committed_to_the_end():
    import asyncio

    from worker.idle import Activity, committed_everything

    class Group:
        def __init__(self, parts, committed, ends):
            self._parts, self._committed, self._ends = parts, committed, ends

        def assignment(self):
            return self._parts

        async def end_offsets(self, parts):
            return {p: self._ends[p] for p in parts}

        async def committed(self, part):
            return self._committed.get(part)

    activity = Activity()
    check = lambda group: asyncio.run(committed_everything(group, activity))  # noqa: E731
    assert not check(Group(set(), {}, {}))  # not joined yet
    assert not check(Group({"p0"}, {}, {"p0": 0}))  # nothing committed yet
    assert not check(Group({"p0"}, {"p0": 4}, {"p0": 5}))
    assert check(Group({"p0", "p1"}, {"p0": 5, "p1": 2}, {"p0": 5, "p1": 2}))
    with activity.working():
        assert not check(Group({"p0"}, {"p0": 5}, {"p0": 5}))


def test_the_worker_does_not_leave_while_the_group_has_lag():
    import asyncio

    from worker.idle import Activity, has_lag, leave_when_idle

    class Group:
        def __init__(self, committed, ends, parts=("p0",), begin=0, fail=False):
            self._c, self._e, self._p, self._b, self._fail = committed, ends, set(parts), begin, fail

        def assignment(self):
            return self._p

        async def end_offsets(self, parts):
            if self._fail:
                raise RuntimeError("broker down")
            return {p: self._e[p] for p in parts}

        async def beginning_offsets(self, parts):
            return {p: self._b for p in parts}

        async def committed(self, part):
            return self._c.get(part)

    lag = lambda group: asyncio.run(has_lag(group))  # noqa: E731
    assert lag(Group({"p0": 4}, {"p0": 5}))
    assert lag(Group({}, {"p0": 3}))  # nothing committed, records waiting
    assert not lag(Group({}, {"p0": 0}))  # nothing committed, nothing waiting
    assert not lag(Group({}, {"p0": 7}, begin=7))  # retention trimmed it all
    assert not lag(Group({"p0": 5}, {"p0": 5}))
    assert not lag(Group({}, {}, parts=()))
    assert lag(Group({"p0": 5}, {"p0": 5}, fail=True))  # unreadable counts as lag

    now = [0.0]
    activity = Activity(lambda: now[0])
    stop = asyncio.Event()
    lagging = [True, True, False]
    reads = []

    async def behind():
        reads.append(1)
        return lagging.pop(0) if lagging else False

    async def tick(_):
        now[0] += 100

    asyncio.run(leave_when_idle(activity, 250, stop, sleep=tick, lagging=behind))
    assert stop.is_set() and len(reads) == 3  # stayed up through two lagging checks, left on the first clear one


def test_settle_wakes_the_worker_for_a_verified_caller_and_answers_whether_it_caught_up():
    import urllib.request

    answers = iter([{"caught_up": False}, {"caught_up": True}])
    server = health.serve(0, lambda: True, None, lambda header: header == "Bearer ok", lambda: next(answers))

    def call(auth):
        req = urllib.request.Request(f"http://127.0.0.1:{server.server_address[1]}/internal/settle", b"", {"Authorization": auth} if auth else {})
        try:
            with urllib.request.urlopen(req) as resp:
                return resp.status, json.load(resp)
        except urllib.error.HTTPError as err:
            return err.code, json.load(err)

    try:
        assert call("")[0] == 401 and call("Bearer other")[0] == 401
        assert call("Bearer ok") == (200, {"caught_up": False})
        assert call("Bearer ok") == (200, {"caught_up": True})
    finally:
        server.shutdown()


def test_the_idle_exit_and_settle_budget_are_read_from_the_environment():
    config = Config.from_env({**ENV, "TRYON_IDLE_EXIT": "300", "TRYON_SETTLE_BUDGET": "15"})
    assert (config.idle_exit, config.settle_budget) == (300.0, 15.0)
    assert Config.from_env(ENV).idle_exit == 0


async def test_a_published_result_settles_common_and_a_failed_wake_never_fails_it():
    from types import SimpleNamespace

    from worker.wake import CommonWaker, WakingProducer

    sent, calls = [], []

    class Inner:
        async def send(self, event, key, data, request_id=None):
            sent.append(event)

        async def dead_letter(self, key, value):
            sent.append("dlq")

    def post(url, headers, timeout):
        calls.append((url, headers))
        return SimpleNamespace(raise_for_status=lambda: None, content=b'{"caught_up": true}', json=lambda: {"caught_up": True})

    waker = CommonWaker("https://common.example/", True, token=lambda audience: "tok", post=post)
    await WakingProducer(Inner(), waker).send("apparule.tryon.render_result", "j1", {})
    assert sent == ["apparule.tryon.render_result"]
    assert calls == [("https://common.example/internal/settle", {"Authorization": "Bearer tok"})]

    def broken(url, headers, timeout):
        raise OSError("down")

    assert await CommonWaker("https://common.example", False, post=broken).settle("x") == "failed"
    assert await CommonWaker("", False).settle("x") == "off"
    assert Config.from_env({**ENV, "WAKE_COMMON_URL": "https://c", "K_SERVICE": "svc"}).wake_common_url == "https://c"


async def test_keep_awake_pings_only_while_a_record_is_handled():
    """N348: nothing woke the worker again once Cloud Run retired it mid-drape; a busy worker now settles common, which settles it back."""
    import asyncio

    from worker.idle import Activity, keep_awake

    activity, stop, pings, ticks = Activity(), asyncio.Event(), [], []

    async def ping():
        pings.append(len(ticks))

    async def tick(seconds):
        assert seconds == 240
        ticks.append(seconds)
        if len(ticks) == 3:
            activity.finish()  # the drape ended
        if len(ticks) == 4:
            stop.set()

    activity.start()
    await keep_awake(activity, ping, stop, 240, sleep=tick)
    assert pings == [1, 2]
    await keep_awake(Activity(), ping, stop, 0)  # 0 = off
