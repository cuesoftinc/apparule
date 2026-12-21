import { randomUUID } from "node:crypto";
import { PubSub } from "@google-cloud/pubsub";
import { Logger, type OnModuleDestroy } from "@nestjs/common";
import type { Config } from "../config/config";
import type { ContractService } from "../contract/contract.service";
import type { StorageService } from "../storage/storage.service";
import type { BusProducer } from "./bus-producer";
import { buildEnvelope, ENVELOPE_VERSION } from "./envelope";

/** Attribute `product` on every message: the bus is per product on Pub/Sub. */
export const PRODUCT = "apparule";

/** The Pub/Sub topic of the uploads lane (cuelabs.uploads on Kafka). */
export const pubsubUploadsTopic = (prefix: string): string =>
  `${prefix}-uploads`;

/**
 * The library retries a publish for up to ten minutes. An upload request has
 * 60 s on Cloud Run, so give up sooner and let the caller answer as it does
 * for a Kafka failure.
 */
const PUBLISH_TIMEOUT_MS = 20_000;

/** The calls this producer makes on a Pub/Sub topic (a fake in tests). */
export interface PublishTopic {
  publishMessage(message: {
    data: Buffer;
    attributes: Record<string, string>;
    orderingKey?: string;
  }): Promise<string>;
  resumePublishing(orderingKey: string): void;
}

/**
 * Publishes validated envelopes on the product's own Pub/Sub topic
 * (BUS_DRIVER=pubsub). A push subscription delivers them to api/common, so
 * there is nothing to wake. The ordering key is today's Kafka key (the
 * target id), and common's uploads subscription keeps per-key order.
 * Credentials are the runtime service account; PUBSUB_EMULATOR_HOST selects
 * the emulator.
 */
export class PubSubProducerService implements BusProducer, OnModuleDestroy {
  private readonly logger = new Logger(PubSubProducerService.name);
  private readonly client: PubSub | undefined;
  private readonly topic: PublishTopic;
  /** Pub/Sub has no connection to wait for; /ready checks the bucket only. */
  readonly isReady = true;

  constructor(
    bus: Config["bus"],
    private readonly contract: ContractService,
    private readonly storage: StorageService,
    topic?: PublishTopic,
  ) {
    if (topic) {
      this.topic = topic;
    } else {
      this.client = new PubSub({ projectId: bus.project });
      // One message per upload: send it at once instead of waiting to fill a batch.
      this.topic = this.client.topic(pubsubUploadsTopic(bus.topicPrefix), {
        messageOrdering: true,
        batching: { maxMessages: 1 },
      });
    }
  }

  async onModuleDestroy(): Promise<void> {
    await this.client?.close();
  }

  async send(
    event: string,
    key: string,
    data: object,
    requestId: string = randomUUID(),
  ): Promise<void> {
    const envelope = await buildEnvelope(
      this.contract,
      this.storage,
      event,
      data,
      requestId,
    );
    const attributes: Record<string, string> = {
      type: envelope.type,
      schema_version: ENVELOPE_VERSION,
      product: PRODUCT,
    };
    if (envelope.request_id) attributes.request_id = envelope.request_id;
    try {
      const messageId = await withTimeout(
        this.topic.publishMessage({
          data: Buffer.from(JSON.stringify(envelope)),
          attributes,
          ...(key ? { orderingKey: key } : {}),
        }),
        PUBLISH_TIMEOUT_MS,
      );
      this.logger.log({
        message: "published to pubsub",
        step: "publish",
        type: envelope.type,
        message_id: messageId,
      });
    } catch (error) {
      // A failed ordered publish pauses its key until resumed; the caller's retry (or the next upload) sends again.
      if (key) this.topic.resumePublishing(key);
      throw error;
    }
  }
}

const withTimeout = async <T>(work: Promise<T>, ms: number): Promise<T> => {
  let timer: ReturnType<typeof setTimeout> | undefined;
  const deadline = new Promise<never>((_, reject) => {
    timer = setTimeout(
      () => reject(new Error(`pubsub publish timed out after ${ms} ms`)),
      ms,
    );
  });
  try {
    return await Promise.race([work, deadline]);
  } finally {
    clearTimeout(timer);
  }
};
