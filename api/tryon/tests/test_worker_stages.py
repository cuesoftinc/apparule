"""The pipeline adapters and the worker's plumbing: command construction, parsing, config, stores, health. No GPU, ssh, model or network.

Needs only the standard library, except where a test says so (numpy, the media venv's jsonschema)."""

from __future__ import annotations

import asyncio
import json
import sys
import threading
import time
import urllib.request
from pathlib import Path

import pytest

from worker import health
from worker.config import Config, ConfigError, DrapeConfig
from worker.drape import BODIES, SSH, TOOLS, DrapeStage, LocalDrapeStage
from worker.results import UNKNOWN_REASON, failed_result, looks_transient, plain_reason
from worker.runner import Runner, StageError
from worker.store import LocalStore

CFG = DrapeConfig(
    host="gpu1",
    remote_dir="work/tryon-g3d",
    remote_env="/home/me/my work/env.sh",
    remote_python="py",
    steps=500,
    g3d_root="/data/g3d",
    garmentcode_dir="/opt/GarmentCode",
    timeout_bin="timeout",
)
JOB = "3c4d5e6f-7a8b-4c9d-8e0f-1a2b3c4d5e6f"


def stage() -> DrapeStage:
    return DrapeStage(CFG, Runner())


def test_the_box_command_runs_garment_box_under_timeout_with_its_env():
    s = stage()
    body, name = s.names({"wearer": "female"}, JOB)
    assert (body, name) == ("f1", f"{JOB}__f1")
    assert s.box_command(name, body, Path("/data/g3d/design/x.json")) == [
        "timeout",
        "900",
        s.cfg.box_python or __import__("sys").executable,
        str(TOOLS / "garment_box.py"),
        name,
        "f1",
        "/data/g3d/design/x.json",
        "--res",
        "1.0",
    ]
    env = s.box_env({"PATH": "/bin"})
    assert env == {"PATH": "/bin", "TRYON_G3D_ROOT": "/data/g3d", "GARMENTCODE_DIR": "/opt/GarmentCode"}
    assert stage().names({"wearer": "male"}, JOB)[0] == BODIES["male"] == "m1"
    assert stage().names({"wearer": "female", "body": "reference"}, JOB)[0] == "f_avg"
    assert stage().names({"wearer": "male", "body": "reference"}, JOB)[0] == "m_avg"


def test_separate_garments_are_one_box_each_the_bottom_first():
    design = {"pieces": [{"role": "bottom", "settings": {"meta.bottom": "Pants"}}, {"role": "top", "settings": {"meta.upper": "Shirt"}}]}
    assert [n for n, _ in DrapeStage.pieces("job__f1", design)] == ["job__f1-bottom", "job__f1-top"]
    assert DrapeStage.pieces("job__f1", {"settings": {}}) == [("job__f1", {"settings": {}})]


def test_the_ssh_host_drapes_one_garment_and_says_so_for_separates():
    design = {"pieces": [{"role": "bottom", "settings": {}}, {"role": "top", "settings": {}}]}
    with pytest.raises(StageError, match="Separate garments"):
        stage()({"design": design, "wearer": "female"}, JOB)


def test_every_ssh_and_rsync_runs_under_timeout():
    s = stage()
    name = f"{JOB}__f_avg"
    commands = [*s.upload_commands(name), s.drape_command(name, "f_avg"), s.fetch_command(name, Path("/data/g3d/sim/x.npz")), s.cleanup_command(name)]
    assert len(commands) == 5
    for argv in commands:
        assert argv[0] == "timeout" and argv[1].isdigit() and int(argv[1]) > 0
        assert argv[2] in ("ssh", "rsync")
        assert argv[2] != "rsync" or "BatchMode=yes" in argv[argv.index("-e") + 1]
    assert [c[1] for c in commands] == ["60", "60", "2400", "60", "60"]


def test_the_upload_sends_the_script_and_the_box_folder_to_the_host():
    s = stage()
    script, box = s.upload_commands("n")
    assert script[-2:] == [str(TOOLS / "drape_warp.py"), "gpu1:work/tryon-g3d/drape_warp.py"]
    assert box[-2:] == ["/data/g3d/box/n/", "gpu1:work/tryon-g3d/box/n/"]
    custom = DrapeStage(DrapeConfig(host="h", remote_dir="d", remote_script="/opt/drape_warp.py"), Runner())
    assert custom.upload_commands("n")[0][-1] == "h:/opt/drape_warp.py"


def test_the_drape_runs_remotely_after_sourcing_the_cuda_setup_with_every_word_quoted():
    s = stage()
    argv = s.drape_command("n", "f_avg")
    assert argv[:2] == ["timeout", "2400"] and argv[2 : 2 + len(SSH.split())] == SSH.split() and argv[-2] == "gpu1"
    line = argv[-1]
    assert line == (
        "cd work/tryon-g3d && . '/home/me/my work/env.sh' >/dev/null && mkdir -p sim && py work/tryon-g3d/drape_warp.py box n work/tryon-g3d/root anny_f_avg sim/n.npz --steps 500"
    )
    assert "rm -rf" in s.cleanup_command("n")[-1] and "box/n" in s.cleanup_command("n")[-1]


def test_a_name_with_odd_characters_stays_one_shell_word():
    line = stage().remote_script_line("a b;rm -rf x", "f_avg")
    assert "'a b;rm -rf x'" in line and "'sim/a b;rm -rf x.npz'" in line


def test_the_fetch_brings_the_npz_back_to_the_given_path():
    assert stage().fetch_command("n", Path("/data/g3d/sim/n.npz"))[-2:] == ["gpu1:work/tryon-g3d/sim/n.npz", "/data/g3d/sim/n.npz"]


def test_the_drape_stage_needs_a_host():
    with pytest.raises(ConfigError, match="DRAPE_HOST"):
        DrapeStage(DrapeConfig(), Runner())


def test_the_local_stage_drapes_on_this_machine_without_ssh_or_a_host_to_clean(tmp_path):
    class Spy(Runner):
        def __init__(self):
            super().__init__()
            self.commands = []

        def run(self, argv, what, limit, env=None):
            self.commands.append((what, argv))
            return ""

    spy = Spy()
    local = LocalDrapeStage(DrapeConfig(steps=300, drape_timeout=900, box_python="gc-python", timeout_bin="timeout"), spy, tmp_path)
    result = tmp_path / "sim" / "n.npz"
    local.simulate("n", "f_avg", result)
    assert spy.commands == [
        (
            "The cloth drape",
            ["timeout", "900", sys.executable, str(TOOLS / "drape_open.py"), str(tmp_path / "box"), "n", str(tmp_path / "root"), "anny_f_avg", str(result), "--steps", "300"],
        )
    ]
    local._tidy(["n"], [tmp_path / "d.json"], result)
    assert len(spy.commands) == 1
    assert not any(a in ("ssh", "rsync") for _, argv in spy.commands for a in argv)


def test_read_drape_takes_the_last_frame_and_the_sim_body(tmp_path):
    np = pytest.importorskip("numpy")
    from worker.drape import read_drape

    frames = np.stack([np.zeros((4, 3), np.float32), np.ones((4, 3), np.float32)])
    np.savez(
        tmp_path / "d.npz", frames=frames, faces=np.array([[0, 1, 2]], np.int32), body_v=np.ones((5, 3), np.float32), body_f=np.array([[0, 1, 2]], np.int32), frame_s=np.zeros(2)
    )
    cloth_v, cloth_f, body_v, body_f = read_drape(tmp_path / "d.npz")
    assert cloth_v.sum() == 12 and cloth_f.shape == (1, 3) and body_v.shape == (5, 3) and body_f.dtype == np.int64
    np.savez(tmp_path / "bad.npz", frames=np.full((1, 4, 3), np.nan), faces=cloth_f, body_v=body_v, body_f=body_f)
    with pytest.raises(StageError, match="blew up"):
        read_drape(tmp_path / "bad.npz")
    np.savez(tmp_path / "none.npz", frames=np.zeros((0, 4, 3)), faces=cloth_f, body_v=body_v, body_f=body_f)
    with pytest.raises(StageError, match="no frames"):
        read_drape(tmp_path / "none.npz")


def test_the_runner_reports_exit_codes_and_timeouts_in_plain_words():
    r = Runner()
    assert r.run(["echo", "hi"], "Say hi", 5).strip() == "hi"
    with pytest.raises(StageError, match=r"Fail failed \(exit 3\)"):
        r.run(["sh", "-c", "exit 3"], "Fail", 5)
    with pytest.raises(StageError, match="timed out"):
        r.run(["sh", "-c", "exit 124"], "Slow", 5)


def test_the_runner_cancels_a_running_command_and_refuses_new_ones():
    r = Runner()
    errors = []

    def go():
        try:
            r.run(["sleep", "30"], "Wait", 60)
        except StageError as exc:
            errors.append(str(exc))

    t = threading.Thread(target=go)
    started = time.monotonic()
    t.start()
    time.sleep(0.3)
    r.cancel()
    t.join(5)
    assert not t.is_alive() and errors == ["Wait was cancelled"] and time.monotonic() - started < 5
    with pytest.raises(StageError, match="cancelled"):
        r.run(["echo"], "Again", 5)
    r.reset()
    assert r.run(["echo", "x"], "Again", 5).strip() == "x"


def test_plain_reason_drops_the_class_name_and_keeps_to_200_characters():
    assert plain_reason("DesignError: No garment found in the picture.") == "No garment found in the picture."
    assert plain_reason("worker.runner.StageError:  The cloth drape\ntimed out") == "The cloth drape timed out"
    assert plain_reason("nothing special") == "nothing special"
    assert plain_reason("") == plain_reason(None) == UNKNOWN_REASON
    assert len(plain_reason("y" * 500)) == 200


def test_which_failures_look_transient():
    for reason in ("The cloth drape timed out", "Sending the garment lost its connection (exit 255)", "ssh: connect to host gpu1 port 22: Connection refused", "Broken pipe"):
        assert looks_transient(reason), reason
    for reason in ("No garment found in the picture.", "The garment reading was not usable: shirt.length=9 outside [0.5, 3.5]", "The cloth drape blew up", None):
        assert not looks_transient(reason), reason


def test_failed_result_shape():
    assert failed_result({"job_id": JOB, "post_id": None, "sketch_id": "s"}, "No") == {
        "job_id": JOB,
        "post_id": None,
        "sketch_id": "s",
        "status": "failed",
        "glb_key": None,
        "preview_key": None,
        "design_key": None,
        "wearer": None,
        "base_colour": None,
        "reason": "No",
    }


def test_config_reads_the_environment_and_names_what_is_missing():
    with pytest.raises(ConfigError, match="KAFKA_BROKERS, STORAGE_BUCKET, STORAGE_PREFIX"):
        Config.from_env({})
    with pytest.raises(ConfigError, match="STORAGE_LOCAL_DIR"):
        Config.from_env({"KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "p", "STORAGE_DRIVER": "local"})
    with pytest.raises(ConfigError, match="TRYON_JOB_TIMEOUT is not a number"):
        Config.from_env({"KAFKA_BROKERS": "k:9092", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "p", "TRYON_JOB_TIMEOUT": "soon"})
    c = Config.from_env({"KAFKA_BROKERS": "a:1, b:2", "STORAGE_BUCKET": "b", "STORAGE_PREFIX": "/apparule/stg/", "DRAPE_HOST": "gpu1", "TRYON_STORE": "/var/tryon"})
    assert (c.kafka_broker_list, c.storage_prefix, c.kafka_group, c.dlq_topic, c.job_timeout, c.attempts) == (
        ["a:1", "b:2"],
        "apparule/stg",
        "apparule-tryon",
        "apparule.tryon.dead_letter",
        3000.0,
        3,
    )
    assert (c.store, c.drape.host, c.drape.steps, c.request_topic) == ("/var/tryon", "gpu1", 1000, "cuelabs.requests")
    assert c.max_poll_interval_ms > c.job_timeout * 1000
    # Each drape execution takes 4 vCPU of the project's Cloud Run quota: 10 at once starved every other service.
    assert c.jobs.drape_concurrency == 2


def test_the_local_store_keeps_keys_inside_its_directory(tmp_path):
    store = LocalStore(tmp_path / "bucket")

    async def go():
        await store.put("apparule/local/media/x/0.jpg", b"jpeg", "image/jpeg")
        assert await store.get("apparule/local/media/x/0.jpg") == b"jpeg"
        assert await store.exists("apparule/local/media/x/0.jpg") and not await store.exists("apparule/local/media/x/1.jpg")
        with pytest.raises(Exception, match="apparule/local/nope"):
            await store.get("apparule/local/nope")
        with pytest.raises(ValueError, match="outside"):
            await store.put("../escape", b"x", "text/plain")

    asyncio.run(go())
    assert not (tmp_path / "escape").exists()


def test_the_health_endpoint_answers_health_and_ready():
    ready = {"on": False}
    server = health.serve(0, lambda: ready["on"])
    try:
        base = f"http://127.0.0.1:{server.server_address[1]}"
        assert json.load(urllib.request.urlopen(base + "/health", timeout=5)) == {"status": "healthy"}
        with pytest.raises(urllib.error.HTTPError) as err:
            urllib.request.urlopen(base + "/ready", timeout=5)
        assert err.value.code == 503
        ready["on"] = True
        assert json.load(urllib.request.urlopen(base + "/ready", timeout=5)) == {"status": "ready"}
    finally:
        server.shutdown()


class _Span:
    def __init__(self, resource):
        self.resource, self.tags, self.error, self.finished = resource, {}, 0, False

    def set_tag(self, key, value):
        self.tags[key] = value

    def finish(self):
        self.finished = True


class _Tracer:
    def __init__(self):
        self.spans, self.flushed = [], []

    def trace(self, name, **kwargs):
        self.spans.append(_Span(kwargs["resource"]))
        return self.spans[-1]

    def flush(self):
        self.flushed.append([s.finished for s in self.spans])


def test_a_request_is_a_server_span_that_ships_before_the_response_is_written(monkeypatch):
    tracer = _Tracer()
    monkeypatch.setattr(health, "_tracer", lambda: tracer)
    monkeypatch.setattr(health, "_continue_trace", lambda *_: None)
    server = health.serve(0, lambda: True, authorize=lambda _h: True, settle=lambda: {"caught_up": True})
    base = f"http://127.0.0.1:{server.server_address[1]}"
    try:
        urllib.request.urlopen(base + "/health", timeout=5).read()
        res = urllib.request.urlopen(urllib.request.Request(base + "/internal/settle", data=b"", method="POST"), timeout=5)
        assert json.load(res) == {"caught_up": True}
    finally:
        server.shutdown()
    (span,) = tracer.spans
    assert (span.resource, span.finished, span.tags["span.kind"], span.tags["http.status_code"]) == ("POST /internal/settle", True, "server", "200")
    assert tracer.flushed == [[True]]


def test_the_local_stage_drafts_free_hems_and_cuffs_to_what_the_drape_showed(tmp_path):
    import json

    reports = [
        {"jacket": {"hem": 9.0, "hem_y": 83.0, "girth": 100.0, "cuff": 0.4, "cuff_girth": 20.0}, "trousers": {"hem": 3.0, "hem_y": 2.0, "hem_floor": 7.0, "girth": 60.0}},
        {"jacket": {"hem": 6.7, "hem_y": 83.0, "girth": 100.0, "cuff": 1.2}, "trousers": {"hem": 3.0, "hem_floor": 2.5}},
        {"jacket": {"hem": 6.9, "hem_y": 76.3, "girth": 100.0, "cuff": 1.2}, "trousers": {"hem": 3.0, "hem_floor": 2.2}},
    ]

    class Spy(Runner):
        def __init__(self):
            super().__init__()
            self.boxed, self.drapes = [], []

        def run(self, argv, what, limit, env=None):
            if "garment_box.py" in " ".join(argv):
                self.boxed.append(json.loads(Path(argv[6]).read_text()))
                return ""
            self.drapes.append(argv)
            return "log\nRESULT " + json.dumps({"ends": reports[len(self.drapes) - 1]}) + "\n"

    spy = Spy()
    local = LocalDrapeStage(DrapeConfig(steps=300, box_python="gc-python", timeout_bin="timeout"), spy, tmp_path)
    jacket = {"role": "top", "settings": {"meta.upper": "Shirt", "sleeve.sleeveless": False}, "floor_param": None}
    trousers = {"role": "bottom", "settings": {"meta.bottom": "Pants"}, "floor_param": "pants.length", "hem_gap": 2.0}
    paths = [tmp_path / "design" / "t.json", tmp_path / "design" / "b.json"]
    paths[0].parent.mkdir()
    (tmp_path / "box" / "jacket").mkdir(parents=True)
    (tmp_path / "box" / "trousers").mkdir()
    local.calibrate([("jacket", jacket), ("trousers", trousers)], "f1", paths, tmp_path / "sim" / "n.npz")
    assert jacket["hem_girth"] == 105.0 and jacket["cuff_girth"] == 23.0  # cut wide enough for the hips and the forearm first
    assert jacket["hem_extra"] == 6.7 and jacket["length_param"] == "shirt.length"  # then as much longer as it still rose
    assert jacket["cuff_extra"] == 1.2 and "hem_girth" not in trousers
    assert trousers["hem_extra"] == 5.0  # floor length, but it hung up 5 cm above its gap: drafted 5 cm further down
    assert len(spy.drapes) == 3 and "--hem-at" not in spy.drapes[0] and spy.drapes[1][-1] == "jacket=83.0,trousers=2.0"


def test_the_local_stage_drafts_a_sleeve_to_the_wrist_to_end_just_past_it(tmp_path):
    import json

    reports = [{"top": {"cuff": 4.0, "cuff_wrist": -3.0}}, {"top": {"cuff": 1.0, "cuff_wrist": -1.3}}]

    class Spy(Runner):
        def __init__(self):
            super().__init__()
            self.drapes = []

        def run(self, argv, what, limit, env=None):
            if "garment_box.py" in " ".join(argv):
                return ""
            self.drapes.append(argv)
            return "RESULT " + json.dumps({"ends": reports[len(self.drapes) - 1]}) + "\n"

    spy = Spy()
    local = LocalDrapeStage(DrapeConfig(steps=300, box_python="gc-python", timeout_bin="timeout"), spy, tmp_path)
    top = {"role": "top", "settings": {"meta.upper": "Shirt", "sleeve.sleeveless": False, "sleeve.length": 1.08}, "floor_param": None}
    path = tmp_path / "design" / "t.json"
    path.parent.mkdir()
    (tmp_path / "box" / "top").mkdir(parents=True)
    local.calibrate([("top", top)], "f1", [path], tmp_path / "sim" / "n.npz")
    assert top["cuff_extra"] == -2.0  # 3 cm past the wrist, not 4 cm short as its cuff's rise said: shortened to end 1 cm past it
    assert len(spy.drapes) == 2


def test_the_local_stage_reads_the_full_drape_and_redrapes_it_once_with_its_ends_corrected(tmp_path):
    import json

    reports = [
        {"gown": {"hem": 3.0, "hem_y": 2.0, "hem_floor": 2.3, "cuff_wrist": -1.2}},  # the short drape: settled where it should
        {"gown": {"hem": 3.0, "hem_y": 2.0, "hem_floor": 5.2, "cuff_wrist": 2.0}},  # the full drape rose 3 cm further: hem and sleeves short
        {"gown": {"hem": 3.0, "hem_y": 2.0, "hem_floor": 2.1, "cuff_wrist": -1.0}},
        {"gown": {"hem": 3.0, "hem_y": 2.0, "hem_floor": 9.0, "cuff_wrist": 5.0}},
    ]

    class Spy(Runner):
        def __init__(self):
            super().__init__()
            self.boxed, self.drapes = [], []

        def run(self, argv, what, limit, env=None):
            if "garment_box.py" in " ".join(argv):
                self.boxed.append(json.loads(Path(argv[6]).read_text()))
                return ""
            self.drapes.append(argv)
            return "RESULT " + json.dumps({"ends": reports[len(self.drapes) - 1]}) + "\n"

    spy = Spy()
    local = LocalDrapeStage(DrapeConfig(steps=1000, box_python="gc-python", timeout_bin="timeout"), spy, tmp_path)
    gown = {"settings": {"meta.upper": "FittedShirt", "meta.bottom": "PencilSkirt", "sleeve.sleeveless": False, "sleeve.length": 1.08}, "floor_param": "pencil-skirt.length"}
    gown["hem_gap"], gown["hem_extra"], gown["cuff_extra"] = 2.0, 7.0, -6.0
    path = tmp_path / "design" / "g.json"
    path.parent.mkdir()
    (tmp_path / "box" / "gown").mkdir(parents=True)
    result = tmp_path / "sim" / "n.npz"
    local.calibrate([("gown", gown)], "f1", [path], result)
    assert len(spy.drapes) == 1 and not spy.boxed  # the short drape put both ends in place: nothing redrafted
    local.simulate("gown", "f1", result)
    assert gown["hem_extra"] == 10.2 and gown["cuff_extra"] == -3.0  # the full drape left the hem 3.2 cm high and the cuff 3 cm short: both moved once
    assert len(spy.boxed) == 1 and len(spy.drapes) == 3  # redrafted once and draped again, never measured a third time
    assert spy.drapes[1][spy.drapes[1].index("--steps") + 1] == "1000" and spy.drapes[1][-1] == "gown=9.0"
    local.simulate("gown", "f1", result)
    assert len(spy.drapes) == 4  # a drape with no calibration before it is not read again
