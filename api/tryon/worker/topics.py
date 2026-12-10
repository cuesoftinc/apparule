"""The two events the worker speaks and the lanes they travel on (api/common/contract/README.md)."""

GARMENT_REQUESTED = "apparule.tryon.garment_requested"
GARMENT_RESULT = "apparule.tryon.garment_result"
RENDER_REQUESTED = "apparule.tryon.render_requested"
RENDER_RESULT = "apparule.tryon.render_result"

TOPIC_REQUESTS = "cuelabs.requests"
TOPIC_RESULTS = "cuelabs.results"

TOPIC_FOR = {GARMENT_REQUESTED: TOPIC_REQUESTS, GARMENT_RESULT: TOPIC_RESULTS, RENDER_REQUESTED: TOPIC_REQUESTS, RENDER_RESULT: TOPIC_RESULTS}
