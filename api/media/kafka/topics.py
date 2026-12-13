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

# Topics: the shared bus's lanes.
TOPIC_UPLOADS = "cuelabs.uploads"
TOPIC_REQUESTS = "cuelabs.requests"
TOPIC_RESULTS = "cuelabs.results"

TOPIC_FOR = {
    TRANSCODE_REQUESTED: TOPIC_REQUESTS,
    TRANSCODE_RESULT: TOPIC_RESULTS,
}
