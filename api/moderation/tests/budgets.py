"""Settings for tests that are not about the deadline.

The defaults are sized to finish inside the request deadline on the deploy's CPU (`test_deadline_budget.py`), which is a small
frame budget. Tests of the sampling and cut logic need long clips and many cuts, and use LARGE: the budgets a model ten times
faster would allow. Tests that set a very short deadline use FAST so that the budgets still fit it.
"""

LARGE = {
    "video_max_frames": 240,
    "video_max_cuts": 120,
    "max_request_frames": 480,
    "video_max_decoded_pixels": 6_000_000_000,
    "model_seconds_per_frame": 0.1,
}
FAST = {"model_seconds_per_frame": 0.001, "decode_seconds_per_gpx": 0.0}
