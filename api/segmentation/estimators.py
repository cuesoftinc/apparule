"""The estimators a capture can be measured with, by name: the production `mediapipe_2d_v2` and the learned `anny_fit_v1`."""

from pipeline import METHOD as DEFAULT_METHOD
from pipeline import CapturePipeline

METHODS = (DEFAULT_METHOD, "anny_fit_v1")


def build_pipeline(method: str = DEFAULT_METHOD, store=None, analyzer=None, **kwargs) -> CapturePipeline:
    """A CapturePipeline whose estimator is `method`. The learned one needs torch and anny for its body and a trained models folder."""
    if method == DEFAULT_METHOD:
        return CapturePipeline(store, analyzer, **kwargs)
    if method == "anny_fit_v1":
        from anny_fit.pipeline import AnnyFitPipeline

        return AnnyFitPipeline(store, analyzer, **kwargs)
    raise ValueError(f"unknown estimator {method!r}; one of {', '.join(METHODS)}")
