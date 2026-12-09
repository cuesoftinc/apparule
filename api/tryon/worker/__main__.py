"""`python -m worker`: consumes apparule.tryon.garment_requested and answers apparule.tryon.garment_result. Config is the environment (see worker/config.py)."""

from __future__ import annotations

import asyncio
import logging
import signal

from . import health, logs, processor
from .config import Config, ConfigError
from .contract import Contract
from .dispatcher import Dispatcher
from .envelope import EnvelopeProducer
from .handler import GarmentHandler
from .kafka_io import Consumer, KafkaSender
from .render_handler import RenderHandler, make_provider
from .store import from_config
from .topics import GARMENT_REQUESTED, RENDER_REQUESTED

log = logging.getLogger("tryon.worker")


def _base(config: Config) -> dict:
    return {"base_clothing_dir": config.base_clothing_dir} if config.base_clothing_dir else {}


def handlers_for(config: Config, store, producer, renders) -> tuple[dict, processor.GarmentProcessor | None]:
    """Renders always; garments only when GARMENTCODE_DIR is set (the GPU host); without it garment_requested is skipped."""
    handlers = {RENDER_REQUESTED: renders}
    if not config.drape.garmentcode_dir:
        return handlers, None
    garments = processor.build(config)
    handlers[GARMENT_REQUESTED] = GarmentHandler(
        store,
        producer,
        garments,
        config.store,
        config.storage_prefix,
        job_timeout=config.job_timeout,
        transient_wait=config.transient_wait,
        cancel_grace=config.cancel_grace,
    )
    return handlers, garments


async def run(config: Config) -> None:
    contract = Contract(config.contract_dir)
    store = from_config(config)
    sender = KafkaSender(config)
    producer = EnvelopeProducer(sender, contract, store, config.storage_prefix, config.dlq_topic)
    renders = RenderHandler(store, producer, make_provider(config), config.store, config.storage_prefix, config.render_timeout, cancel_grace=config.cancel_grace, **_base(config))
    handlers, garments = handlers_for(config, store, producer, renders)
    dispatcher = Dispatcher(handlers, contract, store, producer, config.storage_prefix, config.attempts, config.backoff, config.max_data_bytes)
    consumer = Consumer(config, dispatcher)
    server = health.serve(config.port, lambda: consumer.running)
    stop = asyncio.Event()
    loop = asyncio.get_running_loop()
    for sig in (signal.SIGINT, signal.SIGTERM):
        loop.add_signal_handler(sig, stop.set)
    await sender.start()
    await consumer.start()
    log.info("tryon worker started", extra={"group": config.kafka_group, "port": config.port})
    try:
        await stop.wait()
    finally:
        if garments is not None:
            garments.cancel()
        await consumer.stop()
        await sender.stop()
        server.shutdown()


def main() -> None:
    try:
        config = Config.from_env()
    except ConfigError as exc:
        raise SystemExit(f"tryon worker: {exc}") from None
    logs.configure(config.log_level)
    asyncio.run(run(config))


if __name__ == "__main__":
    main()
