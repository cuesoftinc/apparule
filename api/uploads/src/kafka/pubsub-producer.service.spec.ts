import { PubSub, type Message } from "@google-cloud/pubsub";
import type { ContractService } from "../contract/contract.service";
import type { StorageService } from "../storage/storage.service";
import {
  PubSubProducerService,
  pubsubUploadsTopic,
  type PublishTopic,
} from "./pubsub-producer.service";
import { CAPTURE_UPLOADED } from "./topics";

const contract = {
  validateData: jest.fn(),
  validateEnvelope: jest.fn(),
} as unknown as ContractService;
const storage = {
  prefix: "apparule/test",
  store: async (
    key: string,
    data: Buffer,
    contentType: string,
    sha256: string,
  ) => ({
    bucket: "b",
    key,
    size: data.length,
    content_type: contentType,
    sha256,
  }),
} as unknown as StorageService;

const bus = {
  driver: "pubsub" as const,
  project: "p",
  topicPrefix: "apparule",
};

const fakeTopic = (publish: PublishTopic["publishMessage"]) => ({
  publishMessage: jest.fn(publish),
  resumePublishing: jest.fn(),
});

describe("PubSubProducerService", () => {
  it("publishes the envelope with attributes and the key as ordering key", async () => {
    const topic = fakeTopic(() => Promise.resolve("m1"));
    await new PubSubProducerService(bus, contract, storage, topic).send(
      CAPTURE_UPLOADED,
      "session-1",
      { a: 1 },
      "req-1",
    );
    const [message] = topic.publishMessage.mock.calls[0];
    expect(message.orderingKey).toBe("session-1");
    expect(message.attributes).toEqual({
      type: CAPTURE_UPLOADED,
      request_id: "req-1",
      schema_version: "1.0",
      product: "apparule",
    });
    const envelope = JSON.parse(message.data.toString());
    expect(envelope).toMatchObject({
      type: CAPTURE_UPLOADED,
      version: "1.0",
      request_id: "req-1",
    });
    expect(envelope.data_ref.key).toMatch(/^apparule\/test\/tmp\/claims\//);
  });

  it("resumes the ordering key and rethrows when the publish fails", async () => {
    const topic = fakeTopic(() => Promise.reject(new Error("unavailable")));
    await expect(
      new PubSubProducerService(bus, contract, storage, topic).send(
        CAPTURE_UPLOADED,
        "k",
        {},
      ),
    ).rejects.toThrow("unavailable");
    expect(topic.resumePublishing).toHaveBeenCalledWith("k");
  });

  it("gives up when the publish never answers", async () => {
    jest.useFakeTimers();
    try {
      const topic = fakeTopic(() => new Promise<string>(() => undefined));
      const result = expect(
        new PubSubProducerService(bus, contract, storage, topic).send(
          CAPTURE_UPLOADED,
          "k",
          {},
        ),
      ).rejects.toThrow("timed out");
      await jest.advanceTimersByTimeAsync(20_000);
      await result;
    } finally {
      jest.useRealTimers();
    }
  });
});

// Against the Pub/Sub emulator: CI sets PUBSUB_EMULATOR_HOST; locally it is skipped without it.
const describeEmulator = process.env.PUBSUB_EMULATOR_HOST
  ? describe
  : describe.skip;

describeEmulator("PubSubProducerService against the emulator", () => {
  const project = "apparule-test";
  const prefix = `uploads-test-${Date.now()}`;
  const client = new PubSub({ projectId: project });
  const producer = new PubSubProducerService(
    { driver: "pubsub", project, topicPrefix: prefix },
    contract,
    storage,
  );

  beforeAll(async () => {
    const [topic] = await client.createTopic(pubsubUploadsTopic(prefix));
    await topic.createSubscription(`${prefix}-pull`, {
      enableMessageOrdering: true,
    });
  });

  afterAll(async () => {
    await producer.onModuleDestroy();
    await client.close();
  });

  it("delivers the envelope, attributes and ordering key", async () => {
    const received = new Promise<Message>((resolve, reject) => {
      const subscription = client.subscription(`${prefix}-pull`);
      const timer = setTimeout(
        () => reject(new Error("no message in 15 s")),
        15_000,
      );
      subscription.once("message", (message: Message) => {
        message.ack();
        clearTimeout(timer);
        void subscription.close().then(() => resolve(message));
      });
    });
    await producer.send(CAPTURE_UPLOADED, "session-9", {}, "req-9");
    const message = await received;
    expect(message.orderingKey).toBe("session-9");
    expect(message.attributes.type).toBe(CAPTURE_UPLOADED);
    expect(JSON.parse(message.data.toString()).request_id).toBe("req-9");
  });
});
