"""The image's pinned anny_fit_v1 files: every file AnnyFit reads is pinned, a wrong file is refused and never kept."""

import hashlib

import pytest

from anny_fit import weights
from anny_fit.estimate import AnnyFit, ModelMissing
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
