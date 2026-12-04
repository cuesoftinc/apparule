import type { Config } from "../config/config";
import type { KafkaProducerService } from "../kafka/kafka-producer.service";
import type { WakeService } from "../kafka/wake.service";
import type { StorageService } from "../storage/storage.service";
import type { TicketClaims } from "../ticket/ticket.service";
import { GateService, type CleanedImage } from "./gate.service";
import type { ModerationClient } from "./moderation.client";
import type { Verdict } from "./verdict";

const ticket: TicketClaims = {
  kid: "k1",
  jti: "ticket-1",
  account_id: "account-1",
  target: { kind: "post_media", id: "batch-1" },
  max_files: 1,
  max_bytes: 1,
  iat: 0,
  exp: 0,
};
const allowed = {
  decision_id: "d1",
  outcome: "allowed",
  reason: null,
  message: null,
  gate_kind: "post",
  checks: ["fashion", "safety"],
  model_version: "m",
  policy_version: "p",
  index: null,
  items: [],
} as unknown as Verdict;

describe("GateService media kind", () => {
  const asked: Array<[string, string]> = [];
  const client = {
    check: (kind: string, _files: Buffer[], media?: string) => {
      asked.push([kind, media ?? "image"]);
      return Promise.resolve(allowed);
    },
  } as unknown as ModerationClient;
  const gate = new GateService(
    { moderation: { reviewRetentionHours: 1 } } as Pick<Config, "moderation">,
    client,
    {} as StorageService,
    {} as KafkaProducerService,
    {} as WakeService,
  );
  const image = (media?: CleanedImage["media"]): CleanedImage => ({
    data: Buffer.from("x"),
    width: 1,
    height: 1,
    media,
  });
  beforeEach(() => {
    asked.length = 0;
  });

  it("asks with the photo timeout for photos", async () => {
    await gate.enforce(ticket, [image(), image("image")]);
    expect(asked).toEqual([["post", "image"]]);
  });

  it("asks with the video timeout as soon as one file is a clip", async () => {
    await gate.enforce(ticket, [image(), image("video")]);
    expect(asked).toEqual([["post", "video"]]);
  });
});
