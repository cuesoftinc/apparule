"""Events and lanes (system-design.md §5.3). Schemas for each event live in
api/common/contract.

An event names the envelope's `type` and its schema. Topics are the three
lanes of the shared message bus (api/common/contract/README.md): every
product reads and writes them, so a consumer
reads the type first and skips whatever isn't one of its own events.
"""

# The event media handles.
TRANSCODE_REQUESTED = "apparule.media.transcode_requested"

# The event media sends.
TRANSCODE_RESULT = "apparule.media.transcode_result"

# What media tells common about a live channel (a cut after an unsafe frame, or when the gate cannot answer).
LIVE_STATE = "apparule.live.state"

# Topics: the shared bus's lanes.
TOPIC_UPLOADS = "cuelabs.uploads"
TOPIC_REQUESTS = "cuelabs.requests"
TOPIC_RESULTS = "cuelabs.results"

TOPIC_FOR = {
    TRANSCODE_REQUESTED: TOPIC_REQUESTS,
    TRANSCODE_RESULT: TOPIC_RESULTS,
    LIVE_STATE: TOPIC_RESULTS,
}

# On Pub/Sub (BUS_DRIVER=pubsub) each lane is one topic per product, <PUBSUB_TOPIC_PREFIX>-<suffix>: Pub/Sub names cannot hold
# dots. The Kafka lane names above still identify the lane inside the service (envelope.unwrap).
PUBSUB_SUFFIX = {
    TOPIC_UPLOADS: "uploads",
    TOPIC_REQUESTS: "requests",
    TOPIC_RESULTS: "results",
}


def pubsub_topic_id(prefix: str, event: str) -> str:
    """The Pub/Sub topic id an event is published to."""
    return f"{prefix}-{PUBSUB_SUFFIX[TOPIC_FOR[event]]}"
