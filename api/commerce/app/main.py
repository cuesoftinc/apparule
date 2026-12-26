"""api/commerce: money decisions and notification delivery (system-design.md §4).

No public ingress. HTTP serves /health, /ready, POST /internal/settle and
POST /internal/pubsub. BUS_DRIVER picks how the work arrives: Kafka (default;
compose, Helm, self-host) or Pub/Sub push (GCP: no consumer, no drain, no
broker; every push is handled inside its request). Money (S-6): Paystack events, payouts, refunds, bank-account
verification and reconciliation, each answered with apparule.payments.outcome.
Notify (S-7): push and email for every notification row common writes.
Without a Paystack secret it runs notify-only (self-host, §10.2). In cloud it
scales to zero on request-based CPU (S-14): common settles it after publishing
for it and at the end of every captures pass, and it handles what is waiting
inside POST /internal/settle.
"""

import logging
import time
from contextlib import asynccontextmanager

from fastapi import FastAPI

import payouts
import reconcile
import settle
from app import push
from app.config import get_settings
from contract import Contract
from health import router as health_router
from kafka import topics
from kafka.consumer import Consumer, Dispatcher
from kafka.producer import Producer
from kafka.startup import BUDGET_SECONDS, BrokerGate, connect_all
from notify import Notifier, composer
from notify.brevo import Brevo
from notify.fcm import FCM
from payments import ads as payments_ads
from payments import settle as payments_settle
from payments.failed import ACK_WITHOUT_OUTCOME, failed_outcome
from payments.movements import Movements
from paystack import Paystack
from storage import from_settings
from stripe import Stripe
from telemetry import FlushBeforeResponseEnd
from telemetry import configure as configure_logging

log = logging.getLogger("commerce")


@asynccontextmanager
async def lifespan(app: FastAPI):
    """Runs the service, then drops the routes it added (push, settle), so a second start never serves the first one's closures."""
    base = len(app.router.routes)
    try:
        async with _serve(app):
            yield
    finally:
        del app.router.routes[base:]


@asynccontextmanager
async def _serve(app: FastAPI):
    settings = get_settings()
    configure_logging(settings.log_level, "apparule-api-commerce")
    contract = Contract(settings.contract_dir)
    store = from_settings(settings)
    pubsub = settings.bus_driver == "pubsub"
    if pubsub:
        from kafka.pubsub import PubSubProducer  # keeps the Pub/Sub client out of Kafka runs

        producer = PubSubProducer(settings, contract, store)
    else:
        producer = Producer(settings, contract, store)
    fcm = FCM(settings.google_cloud_project) if settings.google_cloud_project else None
    brevo = Brevo(settings.brevo_api_key, settings.brevo_from_email, settings.brevo_from_name) if settings.brevo_api_key else None
    notifier = Notifier(fcm, brevo, composer(settings.contract_dir, settings.web_url), settings.social_window_seconds)
    paystack = Paystack(settings.paystack_key, settings.paystack_base_url) if settings.paystack_key else None
    stripe = Stripe(settings.stripe_secret_key, settings.stripe_base_url) if settings.stripe_secret_key else None
    log.info("starting", extra={"payments": settings.payments_enabled, "stripe": stripe is not None, "push": fcm is not None, "email": brevo is not None})

    async def send(outcome: dict | None, key: str, step: str, started: float, request_id: str | None) -> None:
        if outcome is None:
            return
        await producer.send(topics.PAYMENTS_OUTCOME, key, outcome, request_id)
        log.info(
            "outcome sent",
            extra={"step": step, "kind": outcome["kind"], "outcome_id": outcome["outcome_id"], "reason": outcome.get("reason"), "ms": round((time.monotonic() - started) * 1000)},
        )

    async def on_notification(msg: dict, request_id: str | None) -> None:
        await notifier.deliver(msg)
        log.info("notification delivered", extra={"step": "notify", "kind": msg["kind"], "notification_id": msg["notification_id"]})

    handlers = {topics.NOTIFICATION_CREATED: on_notification}

    if settings.payments_enabled:

        async def on_provider_event(msg: dict, request_id: str | None) -> None:
            start = time.monotonic()
            outcome = payments_settle.decide(msg, settings.platform_fee_bps)
            key = payments_settle.ordering_key(outcome, msg)
            await send(outcome, key, "payments.provider_event", start, request_id)
            if outcome and outcome["kind"] == "ad_charge_settled":
                state = payments_ads.state_after_charge(msg, outcome)
                await producer.send(topics.ADS_CAMPAIGN_STATE, state["campaign_id"], state, request_id)

        async def on_ad_spend(msg: dict, request_id: str | None) -> None:
            state = payments_ads.spend(msg)
            if state is not None:
                await producer.send(topics.ADS_CAMPAIGN_STATE, state["campaign_id"], state, request_id)
                log.info("ad spend recognised", extra={"step": "ads.spend_batch", "campaign_id": state["campaign_id"], "state": state["state"]})

        async def on_ad_refund(msg: dict, request_id: str | None) -> None:
            start = time.monotonic()
            for outcome in await payments_ads.refund(msg, paystack, stripe):
                await send(outcome, msg["campaign_id"], "ads.refund_requested", start, request_id)

        handlers |= {
            topics.PROVIDER_EVENT: on_provider_event,
            topics.ADS_SPEND_BATCH: on_ad_spend,
            topics.ADS_REFUND_REQUESTED: on_ad_refund,
        }

    if paystack is not None or stripe is not None:
        movements = Movements(paystack, settings.platform_fee_bps, stripe)

        async def on_transition(msg: dict, request_id: str | None) -> None:
            start = time.monotonic()
            for outcome in await movements.outcomes(msg):
                await send(outcome, msg["request_id"], "orders.transition", start, request_id)

        handlers |= {topics.ORDERS_TRANSITION: on_transition}

    if paystack is not None:

        async def on_recipient(msg: dict, request_id: str | None) -> None:
            start = time.monotonic()
            await send(await payouts.verify(paystack, msg), msg["designer_id"], "payouts.recipient_requested", start, request_id)

        async def on_reconcile(msg: dict, request_id: str | None) -> None:
            start = time.monotonic()
            mismatches = await reconcile.compare(paystack, msg)
            for outcome in mismatches:
                await send(outcome, "reconcile", "ledger.reconcile_requested", start, request_id)
            log.info("reconciled", extra={"step": "reconcile", "movements": len(msg["movements"]), "mismatches": len(mismatches)})

        handlers |= {
            topics.RECIPIENT_REQUESTED: on_recipient,
            topics.RECONCILE_REQUESTED: on_reconcile,
        }

    async def on_failure(event: str, msg: dict, request_id: str | None) -> bool:
        if event in ACK_WITHOUT_OUTCOME:
            return True
        outcome = failed_outcome(event, msg)
        if outcome is None:
            # Nothing to decide, so nothing is recorded: on Pub/Sub it comes again (each of these is safe to repeat), then
            # dead-letters to the hold (never dropped).
            return False
        key = outcome.get("request_id") or outcome.get("designer_id") or ""
        await send(outcome, key, event.removeprefix("apparule."), time.monotonic(), request_id)
        return True

    if pubsub:
        # No consumer, no broker and nothing to drain: Pub/Sub pushes each message to /internal/pubsub. /internal/settle stays for the
        # Cloud Scheduler job that calls it every minute, and only sends the push summaries whose window closed.
        async def run_settle(budget: float) -> dict:
            return {"caught_up": True, "summaries": await notifier.flush_due()}

        if not settings.internal_audience or not settings.pubsub_push_invoker_list:
            log.error("INTERNAL_AUDIENCE and PUBSUB_PUSH_INVOKERS must be set: every push will be refused")
        app.include_router(
            push.router([Dispatcher(handlers, contract, store, on_failure)], settings.internal_audience, settings.pubsub_push_invoker_list, hold=getattr(producer, "hold", None))
        )
        app.include_router(settle.router(run_settle, settings.internal_audience, settings.internal_invoker_list))
        consumer = None
        restore_connects = None
        await producer.start()
        app.state.ready = lambda: True
    else:
        consumer = Consumer("commerce", handlers, settings, contract, store, on_failure, background=not settings.on_cloud_run)

        async def run_settle(budget: float) -> dict:
            """Drain what is waiting, then send the push summaries whose window closed."""
            caught_up = await consumer.drain(budget * 0.8)
            return {"caught_up": caught_up, "summaries": await notifier.flush_due()}

        app.include_router(settle.router(run_settle, settings.internal_audience, settings.internal_invoker_list))
        gate = BrokerGate()
        restore_connects = gate.install()

        async def brokers_ready(until: float) -> bool:
            return await gate.wait_for_brokers(settings.kafka_broker_list, until)

    try:
        if consumer is not None:
            deadline = time.monotonic() + BUDGET_SECONDS
            await connect_all([("producer", producer.start), ("consumer", consumer.start)], deadline, ready=brokers_ready)
            app.state.consumers = [consumer]
        try:
            yield
        finally:
            if consumer is not None:
                await consumer.stop()
            await producer.stop()
            await notifier.aclose()
            for client in (paystack, stripe, fcm, brevo):
                if client is not None:
                    await client.aclose()
    finally:
        if restore_connects is not None:
            restore_connects()


app = FastAPI(title="apparule-api-commerce", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)
# On request-based CPU a span written after the response waits for the next request: send them before the last byte.
app.include_router(health_router)

# What uvicorn serves: the app inside the wrapper that ships the request's spans before its last byte (request-based CPU).
asgi = FlushBeforeResponseEnd(app)
