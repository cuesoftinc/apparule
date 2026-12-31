"""The estimators a capture can be measured with, by name: the corrected formulas `mediapipe_2d_v3` (the service's default), the first ones
`mediapipe_2d_v2` and the Anny fit `anny_fit_v1`."""

from pipeline import METHOD as DEFAULT_METHOD
from pipeline import TAILOR_METHOD, CapturePipeline, TailorPipeline

METHODS = (DEFAULT_METHOD, TAILOR_METHOD, "anny_fit_v1")


def build_pipeline(method: str = DEFAULT_METHOD, store=None, analyzer=None, threads: int = 0, **kwargs) -> CapturePipeline:
    """A CapturePipeline whose estimator is `method`. The Anny fit needs torch and anny for its body and a trained models folder, and runs
    torch on `threads` threads (0: torch's default)."""
    if method == DEFAULT_METHOD:
        return CapturePipeline(store, analyzer, **kwargs)
    if method == TAILOR_METHOD:
        return TailorPipeline(store, analyzer, **kwargs)
    if method == "anny_fit_v1":
        from anny_fit.pipeline import AnnyFitPipeline

        return AnnyFitPipeline(store, analyzer, threads=threads, **kwargs)
    raise ValueError(f"unknown estimator {method!r}; one of {', '.join(METHODS)}")
