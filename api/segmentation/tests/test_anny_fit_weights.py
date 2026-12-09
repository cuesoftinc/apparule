"""The image's pinned model files: every file AnnyFit reads is pinned, the pinned model is the default one, a wrong file is refused and never kept."""

import hashlib
import re
from pathlib import Path

import pytest

from anny_fit import weights
from anny_fit.estimate import MODEL_FOLDER, AnnyFit, ModelMissing
from benchmark.body_truth import TRUTH_DEFINITIONS
from tests.test_anny_fit import stub_model


def pins_of(folder):
    return {p.name: hashlib.sha256(p.read_bytes()).hexdigest() for p in sorted(folder.iterdir())}


def test_every_file_the_fit_reads_is_pinned(tmp_path):
    stub_model(tmp_path)
    assert set(weights.FILES) == {p.name for p in tmp_path.iterdir()}
    for name in weights.FILES:
        (tmp_path / name).unlink()
        with pytest.raises(ModelMissing):
            AnnyFit(tmp_path)
        stub_model(tmp_path)


SEGMENTATION = Path(__file__).resolve().parents[1]


def test_the_pinned_release_is_the_default_model_where_the_image_and_compose_load_it():
    assert weights.MODEL == MODEL_FOLDER
    assert weights.TRUTH_DEFINITIONS == TRUTH_DEFINITIONS
    assert weights.BASE_URL.rsplit("/", 1)[1] == MODEL_FOLDER.replace("_", "-")
    assert re.search(r"^ENV ANNY_FIT_MODELS=(\S+)", (SEGMENTATION / "Dockerfile").read_text(), re.M)[1] == f"/models/{MODEL_FOLDER}"
    compose = (SEGMENTATION.parents[1] / "docker-compose.yml").read_text()
    assert re.findall(r"ANNY_FIT_MODELS: (\S+)", compose) == [f"/models/{MODEL_FOLDER}"]
    assert re.findall(r"models/(\w+)}:/models/(\w+):ro", compose) == [(MODEL_FOLDER, MODEL_FOLDER)]


def test_the_pins_are_sha256_and_point_at_one_release_folder():
    assert all(len(pin) == 64 and int(pin, 16) >= 0 for pin in weights.FILES.values())
    assert weights.BASE_URL.startswith("https://") and not weights.BASE_URL.endswith("/")


def test_fetch_keeps_files_that_match_their_pins(tmp_path):
    src, dest = tmp_path / "src", tmp_path / "dest"
    src.mkdir()
    stub_model(src)
    weights.fetch(dest, src.as_uri(), pins_of(src))
    assert pins_of(dest) == pins_of(src)
    assert (dest / "meta.json").read_text() == (src / "meta.json").read_text() and AnnyFit(dest).outputs == AnnyFit(src).outputs


def test_fetch_refuses_a_file_that_is_not_its_pin_and_keeps_nothing_of_it(tmp_path):
    src, dest = tmp_path / "src", tmp_path / "dest"
    src.mkdir()
    stub_model(src)
    pins = pins_of(src)
    (src / "net.npz").write_bytes(b"not the trained network")
    with pytest.raises(weights.WeightsMismatch, match="net.npz"):
        weights.fetch(dest, src.as_uri(), pins)
    assert not (dest / "net.npz").exists() and not (dest / "net.npz.part").exists()


def test_check_names_a_missing_or_changed_file(tmp_path):
    stub_model(tmp_path)
    pins = pins_of(tmp_path)
    weights.check(tmp_path, pins)
    (tmp_path / "envelope.npz").unlink()
    (tmp_path / "meta.json").write_text("{}")
    with pytest.raises(weights.WeightsMismatch, match="meta.json, envelope.npz|envelope.npz"):
        weights.check(tmp_path, pins)


@pytest.mark.parametrize(("args", "base"), [(["d"], weights.BASE_URL), (["d", ""], weights.BASE_URL), (["d", "http://host:8/w/"], "http://host:8/w")])
def test_the_build_fetches_from_the_release_folder_unless_given_another_host(monkeypatch, args, base):
    seen = []
    monkeypatch.setattr(weights, "fetch", lambda dest, base_url: seen.append((str(dest), base_url)))
    weights.main(args)
    assert seen == [("d", base)]


@pytest.mark.parametrize("args", [[], ["--check"], ["-x", "d"], ["d", "u", "extra"]])
def test_a_wrong_command_line_fetches_nothing(monkeypatch, args):
    monkeypatch.setattr(weights, "fetch", lambda *a: pytest.fail("fetched"))
    with pytest.raises(SystemExit):
        weights.main(args)


def test_the_meta_a_training_writes_names_its_sets_and_no_local_path():
    from anny_fit.train import sets_meta

    assert sets_meta([("train-v1", "/home/x/learned/train-r3.npz", "/home/x/data/train-v1")]) == {"train-v1": {"file": "train-r3.npz", "photos": "train-v1"}}
