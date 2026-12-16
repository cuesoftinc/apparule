import { createHash, randomUUID } from "node:crypto";
import {
  Inject,
  Injectable,
  Logger,
  type OnModuleDestroy,
  type OnModuleInit,
} from "@nestjs/common";
import { Kafka, type KafkaConfig, Partitioners, type Producer } from "kafkajs";
import { CONFIG, type Config } from "../config/config";
import { ContractService } from "../contract/contract.service";
import { StorageService } from "../storage/storage.service";
import { UPLOADS_TOPIC } from "./topics";

/** `<major>.<minor>` (envelope.schema.json); consumers reject another major. */
export const ENVELOPE_VERSION = "1.0";

const KAFKA_RETRY_MS = 2_000;

// kafkajs's 1 s default for DNS, TCP and TLS ends the socket before a lost SYN's first retransmits (1 s, 3 s) can connect it;
// 5 s waits for those and no longer, so a connection a new instance's NAT dropped is dialled again on a fresh socket
// instead of being waited out for 10 s (the load test saw 11 to 25 s to connect, each attempt lost at 10 s).
export const KAFKA_CONNECTION_TIMEOUT_MS = 5_000;

/** The kafkajs client options for the service's `kafka` config. */
export function kafkaClientConfig(kafka: Config["kafka"]): KafkaConfig {
  return {
    clientId: "apparule-api-uploads",
    brokers: kafka.brokers,
    connectionTimeout: KAFKA_CONNECTION_TIMEOUT_MS,
    ...(kafka.username
      ? {
          // SASL/SCRAM over TLS, the product's own Kafka user (X-11).
          ssl: kafka.sslCa ? { ca: [kafka.sslCa] } : true,
          sasl: {
            mechanism: "scram-sha-256" as const,
            username: kafka.username,
            password: kafka.password,
          },
        }
      : {}),
  };
}

/**
 * Publishes validated envelopes (api/common/contract/envelope.schema.json) on
 * the CueLABS shared bus. Every product can read its lanes, so the payload is
 * written to tmp/claims/ and the message carries only the pointer
 * (docs/system-design.md §5.3; the bucket's 24 h tmp/ lifecycle removes it).
 */
@Injectable()
export class KafkaProducerService implements OnModuleInit, OnModuleDestroy {
  private readonly logger = new Logger(KafkaProducerService.name);
  private readonly producer: Producer;
  private connected = false;
  private connecting: Promise<void> | undefined;
  private stopped = false;
  private retryTimer: ReturnType<typeof setTimeout> | undefined;

  constructor(
    @Inject(CONFIG) config: Config,
    private readonly contract: ContractService,
    private readonly storage: StorageService,
  ) {
    const kafkaClient = new Kafka(kafkaClientConfig(config.kafka));
    this.producer = kafkaClient.producer({
      idempotent: true,
      maxInFlightRequests: 1,
      allowAutoTopicCreation: false,
      // Keyed partitioning (murmur2). Each topic has one producing service,
      // so the clients' differing hash functions never split a key.
      createPartitioner: Partitioners.DefaultPartitioner,
    });
    this.producer.on("producer.disconnect", () => (this.connected = false));
  }

  async onModuleInit(): Promise<void> {
    // Don't block startup on Kafka: /ready reports it, and the connect retries until it lands. A new instance on
    // Direct VPC egress can have no outbound route for its first seconds.
    void this.connectWithRetry();
  }

  async onModuleDestroy(): Promise<void> {
    this.stopped = true;
    clearTimeout(this.retryTimer);
    await this.producer.disconnect();
  }

  get isConnected(): boolean {
    return this.connected;
  }

  /** Every upload is a request to common, so it gets its own request_id. */
  async send(
    event: string,
    key: string,
    data: object,
    requestId: string = randomUUID(),
  ): Promise<void> {
    this.contract.validateData(event, data);
    const id = randomUUID();
    const body = Buffer.from(JSON.stringify(data));
    const dataRef = await this.storage.store(
      `${this.storage.prefix}/tmp/claims/${id}.json`,
      body,
      "application/json",
      createHash("sha256").update(body).digest("hex"),
    );
    const envelope = {
      type: event,
      version: ENVELOPE_VERSION,
      id,
      produced_at: new Date().toISOString(),
      request_id: requestId,
      data_ref: dataRef,
    };
    this.contract.validateEnvelope(envelope);
    await this.connect();
    await this.producer.send({
      topic: UPLOADS_TOPIC,
      acks: -1,
      messages: [{ key, value: JSON.stringify(envelope) }],
    });
  }

  private async connectWithRetry(): Promise<void> {
    try {
      await this.connect();
    } catch (error) {
      this.logger.warn({
        message: "kafka not reachable yet",
        error: (error as Error).message,
      });
      if (!this.stopped) {
        this.retryTimer = setTimeout(
          () => void this.connectWithRetry(),
          KAFKA_RETRY_MS,
        );
      }
    }
  }

  /** One connect at a time: a request that arrives while the startup connect runs waits for it, it does not dial a second socket. */
  private connect(): Promise<void> {
    if (this.connected) return Promise.resolve();
    this.connecting ??= this.dial().finally(
      () => (this.connecting = undefined),
    );
    return this.connecting;
  }

  private async dial(): Promise<void> {
    const started = Date.now();
    await this.producer.connect();
    this.connected = true;
    this.logger.log({
      message: "kafka connected",
      elapsed_ms: Date.now() - started,
    });
  }
}
