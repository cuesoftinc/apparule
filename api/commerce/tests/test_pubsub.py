"""The Pub/Sub publisher against the emulator (PUBSUB_EMULATOR_HOST, e.g. localhost:8683; CI starts one). Skipped when no emulator is configured."""

import json
import os
import uuid
from types import SimpleNamespace

import pytest
from google.cloud import pubsub_v1

from kafka import topics
from kafka.pubsub import PubSubProducer
from tests.conftest import example

PROJECT = "apparule-test"


def test_topic_ids_follow_the_lane_mapping():
    assert topics.pubsub_topic_id("apparule", topics.ADS_CAMPAIGN_STATE) == "apparule-results"
    assert topics.pubsub_topic_id("x", topics.ORDERS_TRANSITION) == "x-requests"


def test_payment_outcomes_have_their_own_pubsub_topic_and_stay_on_the_kafka_results_lane():
    assert topics.pubsub_topic_id("apparule", topics.PAYMENTS_OUTCOME) == "apparule-payments"
    assert topics.TOPIC_FOR[topics.PAYMENTS_OUTCOME] == topics.TOPIC_RESULTS
    # Only payment outcomes leave the shared lanes.
    others = [event for event in topics.TOPIC_FOR if event != topics.PAYMENTS_OUTCOME]
    assert all(not topics.pubsub_topic_id("p", event).endswith("-payments") for event in others)


emulator = pytest.mark.skipif(not os.environ.get("PUBSUB_EMULATOR_HOST"), reason="PUBSUB_EMULATOR_HOST is not set")


def pull_one(subscriber, subscription: str):
    for _ in range(10):
        response = subscriber.pull(request={"subscription": subscription, "max_messages": 1}, timeout=10)
        if response.received_messages:
            subscriber.acknowledge(request={"subscription": subscription, "ack_ids": [response.received_messages[0].ack_id]})
            return response.received_messages[0].message
    raise AssertionError("nothing was published")


class Lane:
    """A topic (payment outcomes' own by default) with an ordered pull subscription, removed afterwards."""

    def __init__(self, suffix: str = "payments"):
        self.prefix = f"apparule-t{uuid.uuid4().hex[:8]}"
        self.topic = f"projects/{PROJECT}/topics/{self.prefix}-{suffix}"
        self.subscription = f"projects/{PROJECT}/subscriptions/{self.prefix}-pull"
        self.admin = pubsub_v1.PublisherClient()
        self.subscriber = pubsub_v1.SubscriberClient()

    def __enter__(self):
        self.admin.create_topic(request={"name": self.topic})
        self.subscriber.create_subscription(request={"name": self.subscription, "topic": self.topic, "enable_message_ordering": True})
        return self

    def __exit__(self, *exc):
        self.subscriber.delete_subscription(request={"subscription": self.subscription})
        self.admin.delete_topic(request={"topic": self.topic})
        self.subscriber.close()
        self.admin.stop()

    def settings(self):
        return SimpleNamespace(pubsub_project_id=PROJECT, pubsub_topic_prefix=self.prefix, storage_prefix="apparule/test")


@emulator
async def test_a_result_is_published_with_its_envelope_attributes_and_ordering_key(contract, store):
    data = example("payments.outcome")["data"]
    with Lane() as lane:
        producer = PubSubProducer(lane.settings(), contract, store)
        await producer.start()
        try:
            await producer.send(topics.PAYMENTS_OUTCOME, "order-7", data, "req-42")
        finally:
            await producer.stop()
        message = pull_one(lane.subscriber, lane.subscription)
    assert dict(message.attributes) == {"type": topics.PAYMENTS_OUTCOME, "request_id": "req-42", "schema_version": "1.0", "product": "apparule"}
    assert message.ordering_key == "order-7"
    sent = json.loads(message.data)
    contract.validate_envelope(sent)
    assert sent["type"] == topics.PAYMENTS_OUTCOME and sent["request_id"] == "req-42"
    # The same claim-check as on Kafka: the payload is in the store, not on the bus.
    assert "data" not in sent and json.loads(store.objects[sent["data_ref"]["key"]]) == data


@emulator
async def test_request_id_is_left_out_when_there_is_none(contract, store):
    with Lane() as lane:
        producer = PubSubProducer(lane.settings(), contract, store)
        await producer.start()
        try:
            await producer.send(topics.PAYMENTS_OUTCOME, "k", example("payments.outcome")["data"])
        finally:
            await producer.stop()
        message = pull_one(lane.subscriber, lane.subscription)
    assert "request_id" not in message.attributes and message.attributes["product"] == "apparule"


@emulator
async def test_a_missing_topic_fails_the_send_and_the_key_can_be_used_again(contract, store):
    data = example("payments.outcome")["data"]
    settings = SimpleNamespace(pubsub_project_id=PROJECT, pubsub_topic_prefix=f"apparule-absent{uuid.uuid4().hex[:8]}", storage_prefix="apparule/test")
    producer = PubSubProducer(settings, contract, store)
    await producer.start()
    try:
        for _ in range(2):  # the second send must fail on the topic again, not on a paused ordering key
            with pytest.raises(Exception, match="NotFound|not found|404"):
                await producer.send(topics.PAYMENTS_OUTCOME, "order-7", data)
    finally:
        await producer.stop()


async def test_send_before_start_is_an_error(contract, store):
    producer = PubSubProducer(SimpleNamespace(pubsub_project_id=PROJECT, pubsub_topic_prefix="x", storage_prefix="p"), contract, store)
    with pytest.raises(RuntimeError, match="not started"):
        await producer.send(topics.PAYMENTS_OUTCOME, "k", {})
