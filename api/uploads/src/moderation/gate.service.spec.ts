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
    {
      moderation: {
        reviewRetentionHours: 1,
        refusalsPerHour: 5,
        refusalPauseMinutes: 60,
      },
    } as Pick<Config, "moderation">,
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

describe("GateService upload pause", () => {
  let asked = 0;
  let outcome: Verdict["outcome"] = "refused_unsafe";
  const recorded: string[] = [];
  const client = {
    check: () => {
      asked += 1;
      return Promise.resolve({
        ...allowed,
        decision_id: `d${asked}`,
        outcome,
        index: outcome === "allowed" ? null : 0,
      } as Verdict);
    },
  } as unknown as ModerationClient;
  const gate = new GateService(
    {
      moderation: {
        reviewRetentionHours: 1,
        refusalsPerHour: 5,
        refusalPauseMinutes: 60,
      },
    } as Pick<Config, "moderation">,
    client,
    {} as StorageService,
    {
      send: (_topic: string, _key: string, event: { outcome: string }) => {
        recorded.push(event.outcome);
        return Promise.resolve();
      },
    } as unknown as KafkaProducerService,
    {} as WakeService,
  );
  const photo: CleanedImage = { data: Buffer.from("x"), width: 1, height: 1 };
  const capture = (account: string, iat = 0): TicketClaims => ({
    ...ticket,
    account_id: account,
    target: { kind: "capture", id: "session-1" },
    iat,
  });

  it("keeps a ticket issued before the fifth refusal away from the gate", async () => {
    asked = 0;
    outcome = "refused_unsafe";
    const held = capture("paused-account");
    for (let i = 0; i < 5; i++) {
      await expect(gate.enforce(held, [photo])).rejects.toMatchObject({
        status: 422,
      });
    }
    expect(asked).toBe(5);
    const paused = gate.enforce(held, [photo]);
    await expect(paused).rejects.toMatchObject({
      status: 429,
      response: {
        error: {
          code: "uploads_paused",
          message:
            "Several of your uploads were turned away, so uploads are paused for now. Try again in 60 minutes.",
          details: { retry_after: 3600 },
        },
      },
    });
    expect(asked).toBe(5);
    expect(recorded.filter((o) => o === "refused_unsafe")).toHaveLength(5);
  });

  it("never pauses for allowed uploads, nor another account", async () => {
    asked = 0;
    outcome = "allowed";
    for (let i = 0; i < 6; i++) {
      await gate.enforce(capture("busy-account"), [photo]);
    }
    expect(asked).toBe(6);
    outcome = "refused_unsafe";
    await expect(
      gate.enforce(capture("other-account"), [photo]),
    ).rejects.toMatchObject({ status: 422 });
    expect(asked).toBe(7);
  });

  it("lets a ticket common issued after the pause through to the gate", async () => {
    asked = 0;
    outcome = "refused_unsafe";
    for (let i = 0; i < 5; i++) {
      await expect(
        gate.enforce(capture("appealed-account"), [photo]),
      ).rejects.toMatchObject({ status: 422 });
    }
    outcome = "allowed";
    const later = capture("appealed-account", Date.now() / 1000 + 5);
    await expect(gate.enforce(later, [photo])).resolves.toMatchObject({
      outcome: "allowed",
    });
    expect(asked).toBe(6);
  });
});
