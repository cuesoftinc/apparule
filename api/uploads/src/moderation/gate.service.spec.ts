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
        timeoutMs: 10_000,
        videoTimeoutMs: 105_000,
        startWaitMs: 0,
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
        timeoutMs: 10_000,
        videoTimeoutMs: 105_000,
        startWaitMs: 0,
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

describe("GateService one account's turn at the gate", () => {
  interface Call {
    args: unknown[];
    answer: (outcome: Verdict["outcome"] | Error) => void;
  }
  let calls: Call[];
  let recorded: string[];
  let sendFails: boolean;
  let storeFails: boolean;
  const flush = () => new Promise((resolve) => setImmediate(resolve));
  const client = {
    check: (...args: unknown[]) =>
      new Promise<Verdict>((resolve, reject) => {
        const n = calls.length + 1;
        calls.push({
          args,
          answer: (outcome) =>
            outcome instanceof Error
              ? reject(outcome)
              : resolve({
                  ...allowed,
                  decision_id: `d${n}`,
                  outcome,
                  index: outcome === "allowed" ? null : 0,
                } as Verdict),
        });
      }),
  } as unknown as ModerationClient;
  const gateWith = (refusalsPerHour: number) =>
    new GateService(
      {
        moderation: {
          timeoutMs: 10_000,
          videoTimeoutMs: 105_000,
          startWaitMs: 0,
          reviewRetentionHours: 1,
          refusalsPerHour,
          refusalPauseMinutes: 60,
        },
      } as Pick<Config, "moderation">,
      client,
      {
        reviewKey: () => "review/key",
        store: () =>
          storeFails
            ? Promise.reject(new Error("disk"))
            : Promise.resolve({ key: "review/key", size: 1, sha256: "x" }),
      } as unknown as StorageService,
      {
        send: (_topic: string, _key: string, event: { outcome: string }) => {
          if (sendFails) return Promise.reject(new Error("kafka"));
          recorded.push(event.outcome);
          return Promise.resolve();
        },
      } as unknown as KafkaProducerService,
      { common: () => Promise.resolve() } as unknown as WakeService,
    );
  const photo: CleanedImage = { data: Buffer.from("x"), width: 1, height: 1 };
  const clip: CleanedImage = { ...photo, media: "video" };
  const post = (account: string): TicketClaims => ({
    ...ticket,
    account_id: account,
  });
  const settled = (promise: Promise<unknown>) => {
    const result: { status?: number; code?: string; ok?: boolean } = {};
    promise.then(
      () => (result.ok = true),
      (error: {
        status?: number;
        response?: { error?: { code?: string } };
      }) => {
        result.status = error.status;
        result.code = error.response?.error?.code;
      },
    );
    return result;
  };

  beforeEach(() => {
    calls = [];
    recorded = [];
    sendFails = false;
    storeFails = false;
  });
  afterEach(async () => {
    // Answer what is still at the gate so no waiter's timer outlives its test.
    for (let i = 0; i < 20; i++) {
      calls.forEach((call) => call.answer("allowed"));
      await flush();
    }
    jest.useRealTimers();
  });

  it("judges several of an account's uploads at once when it has no refusals", async () => {
    const gate = gateWith(5);
    const sent = Array.from({ length: 5 }, () =>
      gate.enforce(post("calm"), [photo]),
    );
    await flush();
    expect(calls).toHaveLength(5);
    calls.forEach((call) => call.answer("allowed"));
    await Promise.all(sent);
  });

  it("lets no more than the limit reach the gate while an account's refusals pile up", async () => {
    const gate = gateWith(5);
    const sent = Array.from({ length: 12 }, () =>
      gate.enforce(post("flooder"), [photo]),
    );
    const results = sent.map(settled);
    await flush();
    expect(calls).toHaveLength(5);
    // Each refusal narrows the room: 4, 3, 2, 1 at a time, none for the rest.
    for (let i = 0; i < 5; i++) {
      calls[i].answer("refused_unsafe");
      await flush();
    }
    expect(calls).toHaveLength(5);
    expect(results.filter((r) => r.status === 422)).toHaveLength(5);
    expect(results.filter((r) => r.code === "uploads_paused")).toHaveLength(7);
    expect(recorded).toHaveLength(5);
  });

  it("holds the rest back to one at a time as refusals approach the limit", async () => {
    const gate = gateWith(5);
    for (let i = 0; i < 3; i++) {
      const refused = settled(gate.enforce(post("nearly"), [photo]));
      await flush();
      calls[i].answer("refused_unsafe");
      await flush();
      expect(refused.status).toBe(422);
    }
    const sent = Array.from({ length: 4 }, () =>
      gate.enforce(post("nearly"), [photo]),
    );
    sent.map(settled);
    await flush();
    expect(calls).toHaveLength(5);
  });

  it("counts a refusal when recording it fails", async () => {
    const gate = gateWith(5);
    sendFails = true;
    for (let i = 0; i < 5; i++) {
      const refused = settled(gate.enforce(post("unrecorded"), [photo]));
      await flush();
      calls[i].answer("refused_unsafe");
      await flush();
      expect(refused.status).toBe(503);
    }
    const paused = settled(gate.enforce(post("unrecorded"), [photo]));
    await flush();
    expect(paused.code).toBe("uploads_paused");
    expect(calls).toHaveLength(5);
  });

  it("counts a refusal when holding an unsure upload's copies fails", async () => {
    const gate = gateWith(5);
    storeFails = true;
    for (let i = 0; i < 5; i++) {
      const refused = settled(gate.enforce(post("unheld"), [photo]));
      await flush();
      calls[i].answer("refused_unsure");
      await flush();
      expect(refused.status).toBe(503);
    }
    const paused = settled(gate.enforce(post("unheld"), [photo]));
    await flush();
    expect(paused.code).toBe("uploads_paused");
    expect(calls).toHaveLength(5);
  });

  it("frees the slot after an allowed upload and after a gate error", async () => {
    const gate = gateWith(1);
    const first = gate.enforce(post("one-slot"), [photo]);
    const second = settled(gate.enforce(post("one-slot"), [photo]));
    const third = settled(gate.enforce(post("one-slot"), [photo]));
    await flush();
    expect(calls).toHaveLength(1);
    calls[0].answer("allowed");
    await first;
    await flush();
    expect(calls).toHaveLength(2);
    calls[1].answer(new Error("gate down"));
    await flush();
    expect(second.ok).toBeUndefined();
    expect(calls).toHaveLength(3);
    calls[2].answer("allowed");
    await flush();
    expect(third.ok).toBe(true);
  });

  it("frees the slot after a refusal that is answered", async () => {
    const gate = gateWith(2);
    const refused = settled(gate.enforce(post("two-slots"), [photo]));
    await flush();
    calls[0].answer("refused_unsafe");
    await flush();
    expect(refused.status).toBe(422);
    const next = settled(gate.enforce(post("two-slots"), [photo]));
    await flush();
    expect(calls).toHaveLength(2);
    calls[1].answer("allowed");
    await flush();
    expect(next.ok).toBe(true);
  });

  it("keeps one account's queue from holding up another", async () => {
    const gate = gateWith(1);
    const stuck = [1, 2].map(() => gate.enforce(post("busy"), [photo]));
    stuck.map(settled);
    const other = settled(gate.enforce(post("quiet"), [photo]));
    await flush();
    expect(calls).toHaveLength(2);
    calls[1].answer("allowed");
    await flush();
    expect(other.ok).toBe(true);
  });

  it("does not hold anything back where the pause is off", async () => {
    const gate = gateWith(0);
    const sent = Array.from({ length: 12 }, () =>
      gate.enforce(post("unlimited"), [photo]),
    );
    sent.map(settled);
    await flush();
    expect(calls).toHaveLength(12);
  });

  it("stops waiting for its turn at the gate's own timeout", async () => {
    jest.useFakeTimers({ doNotFake: ["setImmediate", "nextTick"] });
    const gate = gateWith(1);
    gate.enforce(post("slow"), [photo]).catch(() => undefined);
    const waiting = settled(gate.enforce(post("slow"), [photo]));
    await flush();
    await jest.advanceTimersByTimeAsync(9_999);
    expect(waiting.status).toBeUndefined();
    await jest.advanceTimersByTimeAsync(1);
    expect(waiting).toEqual({ status: 503, code: "service_unavailable" });
    expect(calls).toHaveLength(1);
  });

  it("gives the gate only what is left of the timeout after the wait", async () => {
    jest.useFakeTimers({ doNotFake: ["setImmediate", "nextTick"] });
    const gate = gateWith(1);
    const first = gate.enforce(post("budget"), [photo]);
    const second = gate.enforce(post("budget"), [photo]);
    await flush();
    expect(calls[0].args[3]).toBe(10_000);
    await jest.advanceTimersByTimeAsync(4_000);
    calls[0].answer("allowed");
    await first;
    await flush();
    expect(calls[1].args[3]).toBe(6_000);
    calls[1].answer("allowed");
    await second;
  });

  it("lets a clip wait as long as the gate takes to judge one", async () => {
    jest.useFakeTimers({ doNotFake: ["setImmediate", "nextTick"] });
    const gate = gateWith(1);
    gate.enforce(post("clips"), [clip]).catch(() => undefined);
    const waiting = settled(gate.enforce(post("clips"), [clip]));
    await flush();
    await jest.advanceTimersByTimeAsync(104_999);
    expect(waiting.status).toBeUndefined();
    await jest.advanceTimersByTimeAsync(1);
    expect(waiting.status).toBe(503);
  });
});
