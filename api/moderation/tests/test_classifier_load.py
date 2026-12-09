import sys
import types

import pytest

import classifier
from app.config import Settings


def test_no_classifier_configured_fails_closed():
    with pytest.raises(RuntimeError, match="fails closed"):
        classifier.load(Settings(classifier=""))


def test_the_fake_is_refused_outside_test_mode():
    with pytest.raises(RuntimeError, match="TEST_MODE"):
        classifier.load(Settings(classifier="fake", test_mode=False))
    assert classifier.load(Settings(classifier="fake", test_mode=True)).version == "fake-1"


def test_a_real_model_plugs_in_by_module_and_factory(monkeypatch):
    class Real:
        version = "real-1"

        def warm_up(self):
            pass

        def classify(self, frames):
            return []

    module = types.ModuleType("fake_plugin")
    module.create = lambda settings: Real()
    monkeypatch.setitem(sys.modules, "fake_plugin", module)
    assert classifier.load(Settings(classifier="fake_plugin:create", test_mode=False)).version == "real-1"


def test_a_factory_that_does_not_return_a_classifier_is_rejected(monkeypatch):
    module = types.ModuleType("bad_plugin")
    module.create = lambda settings: object()
    monkeypatch.setitem(sys.modules, "bad_plugin", module)
    with pytest.raises(RuntimeError, match="FashionClassifier"):
        classifier.load(Settings(classifier="bad_plugin:create"))
    with pytest.raises(RuntimeError, match="package.module:factory"):
        classifier.load(Settings(classifier="nonsense"))


@pytest.mark.parametrize(
    "bad",
    [{"fashion_allow_min": 0.2, "fashion_refuse_max": 0.3}, {"unsafe_refuse_min": 0.0}, {"max_items": 11}, {"classify_concurrency": 0}],
)
def test_bad_thresholds_fail_fast(bad):
    with pytest.raises(ValueError):
        Settings(**bad)
