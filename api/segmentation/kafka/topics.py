"""Events and lanes (system-design.md §5.3). Schemas for each event live in
api/common/contract.

An event names the envelope's `type` and its schema. Topics are the three
lanes of the CueLABS shared message bus (the delivery standard's
shared-messaging.md): every product reads and writes them, so a consumer
reads the type first and skips whatever isn't one of its own events.
"""

# Events segmentation handles or sends.
CAPTURE_READY = "apparule.capture.ready"
CAPTURE_MEASURED = "apparule.capture.measured"
BODY_MESH_REQUESTED = "apparule.body.mesh_requested"
BODY_MESH_RESULT = "apparule.body.mesh_result"

# Topics: the shared bus's lanes.
TOPIC_UPLOADS = "cuelabs.uploads"
TOPIC_REQUESTS = "cuelabs.requests"
TOPIC_RESULTS = "cuelabs.results"

TOPIC_FOR = {
    CAPTURE_READY: TOPIC_REQUESTS,
    CAPTURE_MEASURED: TOPIC_RESULTS,
    BODY_MESH_REQUESTED: TOPIC_REQUESTS,
    BODY_MESH_RESULT: TOPIC_RESULTS,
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
