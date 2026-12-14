import { Inject, Injectable, Logger } from "@nestjs/common";
import { googleIdToken } from "../auth/id-token";
import { CONFIG, type Config } from "../config/config";
import { ContractService } from "../contract/contract.service";
import { ApiError } from "../errors/api-error";
import type { GateKind, Verdict } from "./verdict";

/**
 * The upload gate's one outbound call: api/moderation's POST /v1/moderate,
 * made before anything is stored. Anything but a valid verdict (a timeout, a
 * 5xx, a body that breaks the contract, the service being away) is a 503 to the
 * person: the gate fails closed, never open. The one exception is the gate
 * saying the file itself can never pass (too large, unreadable, a video too
 * long or too large to check): that is the gate's answer about the file, so it
 * goes to the person as it is and they are not told to retry.
 *
 * The gate scales to zero, and a cold start (container, model load, one warm
 * inference) takes one to two minutes; while the project's CPU quota is spent,
 * Cloud Run refuses to start it at all for a while (429, 500 or 503 with no
 * error envelope). A call that finds the gate starting waits for it inside the
 * upload's budget: it asks GET /ready with backoff until the gate answers, then
 * sends the files once more. Only when the budget runs out first is the upload
 * refused, with `details.starting` so the apps keep their "getting ready" state
 * and send again.
 */
/** The gate answers these while it starts up or is replaced; one more try once it is ready usually lands. */
const GATE_STARTING = new Set([502, 503, 504]);
/** Cloud Run's own refusals while it cannot start an instance (quota, no capacity): no error envelope. */
const PLATFORM_REFUSAL = new Set([429, 500]);
/** Waits between /ready probes while the gate starts; the last one repeats. */
const READY_BACKOFF_MS = [1_000, 2_000, 4_000, 8_000];
/** One /ready probe: Cloud Run holds it while the instance starts, so it may wait a while for its answer. */
const READY_PROBE_MS = 30_000;
/** Less than this left after the gate is ready is not worth a send: the upload is refused as starting. */
const MIN_SEND_MS = 2_000;

class GateStarting extends Error {}

const FILE_REFUSALS: Record<number, ReadonlySet<string>> = {
  413: new Set(["file_too_large"]),
  422: new Set(["undecodable_image", "video_too_long", "video_too_large"]),
};

const sleep = (ms: number) =>
  new Promise<void>((resolve) => setTimeout(resolve, Math.max(0, ms)));

@Injectable()
export class ModerationClient {
  private readonly logger = new Logger(ModerationClient.name);
  private readonly base: string;
  private readonly timeoutMs: number;
  private readonly videoTimeoutMs: number;
  private readonly startWaitMs: number;
  private readonly onCloudRun: boolean;

  constructor(
    @Inject(CONFIG)
    config: Pick<Config, "moderation" | "onCloudRun">,
    private readonly contract: ContractService,
  ) {
    this.base = config.moderation.url;
    this.timeoutMs = config.moderation.timeoutMs;
    this.videoTimeoutMs = config.moderation.videoTimeoutMs;
    this.startWaitMs = config.moderation.startWaitMs ?? 0;
    this.onCloudRun = config.onCloudRun;
  }

  /**
   * `media` is "video" when any file is a clip: the gate may then spend up to
   * its whole request deadline decoding and scoring it, so a send waits
   * `videoTimeoutMs`, never less than the gate's own deadline. `budgetMs` is
   * the whole time this call may take, the wait for a starting gate included
   * (the caller's deadline less its queue); no send or probe outlasts it.
   */
  async check(
    kind: GateKind,
    files: Buffer[],
    media: "image" | "video" = "image",
    budgetMs: number = Math.max(
      media === "video" ? this.videoTimeoutMs : this.timeoutMs,
      this.startWaitMs,
    ),
  ): Promise<Verdict> {
    const started = Date.now();
    const deadline = started + budgetMs;
    try {
      return await this.attemptOnce(kind, files, media, budgetMs);
    } catch (first) {
      if (!this.starting(first))
        return this.refuse(kind, files, started, first);
      this.logger.warn({
        message: "moderation starting; waiting for it",
        step: "moderate",
        kind,
        ms: Date.now() - started,
        error: (first as Error).message,
      });
      const ready = await this.waitUntilReady(deadline);
      const left = deadline - Date.now();
      if (!ready || left < MIN_SEND_MS) {
        return this.refuse(kind, files, started, first, true);
      }
      try {
        return await this.attemptOnce(kind, files, media, left);
      } catch (second) {
        return this.refuse(kind, files, started, second, this.starting(second));
      }
    }
  }

  /** A gate that is starting, or that Cloud Run cannot start yet; a timeout counts, since a held request times out. */
  private starting(error: unknown): boolean {
    return (
      error instanceof GateStarting || (error as Error)?.name === "TimeoutError"
    );
  }

  /**
   * Asks the gate's GET /ready, with backoff, until it answers 200 or
   * `deadline` passes. Cloud Run holds a probe while the instance starts, so
   * one probe may wait for the whole start; each is cut at the deadline.
   */
  private async waitUntilReady(deadline: number): Promise<boolean> {
    for (let attempt = 0; ; attempt++) {
      const left = deadline - Date.now();
      if (left <= 0) return false;
      try {
        const res = await fetch(`${this.base}/ready`, {
          headers: await this.headers(),
          signal: AbortSignal.timeout(Math.min(READY_PROBE_MS, left)),
        });
        await res.body?.cancel();
        if (res.ok) return true;
      } catch {
        // Not up yet, or refused by the platform: wait and ask again.
      }
      const pause =
        READY_BACKOFF_MS[Math.min(attempt, READY_BACKOFF_MS.length - 1)];
      if (Date.now() + pause >= deadline) return false;
      await sleep(pause);
    }
  }

  private async headers(): Promise<Record<string, string>> {
    return this.onCloudRun
      ? { Authorization: `Bearer ${await googleIdToken(this.base)}` }
      : {};
  }

  private async attemptOnce(
    kind: GateKind,
    files: Buffer[],
    media: "image" | "video",
    budgetMs: number,
  ): Promise<Verdict> {
    const form = new FormData();
    form.set("kind", kind);
    files.forEach((data, i) =>
      form.append(
        "items",
        new Blob([new Uint8Array(data)], { type: "image/jpeg" }),
        `${i}.jpg`,
      ),
    );
    const headers = await this.headers();
    let res: Response;
    try {
      res = await fetch(`${this.base}/v1/moderate`, {
        method: "POST",
        headers,
        body: form,
        signal: AbortSignal.timeout(
          Math.min(
            media === "video" ? this.videoTimeoutMs : this.timeoutMs,
            budgetMs,
          ),
        ),
      });
    } catch (error) {
      // A refused or dropped connection is a gate not up yet; a timeout is a slow one and is not tried again.
      if ((error as Error).name === "TimeoutError") throw error;
      throw new GateStarting((error as Error).message);
    }
    if (!res.ok) {
      const refusal = await this.fileRefusal(res);
      if (refusal) throw refusal;
      if (GATE_STARTING.has(res.status))
        throw new GateStarting(`status ${res.status}`);
      if (PLATFORM_REFUSAL.has(res.status) && !(await this.enveloped(res)))
        throw new GateStarting(`status ${res.status} from the platform`);
      throw new Error(`status ${res.status}`);
    }
    const verdict = (await res.json()) as Verdict;
    this.contract.validateData("apparule.moderation.verdict", verdict);
    return verdict;
  }

  /**
   * Always throws: the gate's own word about the file, else the 503 that fails
   * the upload closed. `starting` says the gate never came up in time: the apps
   * keep waiting and send again rather than show an error.
   */
  private refuse(
    kind: GateKind,
    files: Buffer[],
    started: number,
    error: unknown,
    starting = false,
  ): never {
    if (error instanceof ApiError) {
      this.logger.warn({
        message: "moderation refused the file itself",
        step: "moderate",
        kind,
        files: files.length,
        ms: Date.now() - started,
        status: error.getStatus(),
      });
      throw error;
    }
    this.logger.error({
      message: "moderation unavailable; upload refused",
      step: "moderate",
      kind,
      files: files.length,
      ms: Date.now() - started,
      starting,
      error: (error as Error).message,
    });
    throw starting
      ? new ApiError(
          503,
          "service_unavailable",
          "The safety check is still starting; try again in a moment",
          { reason: "moderation_unavailable", starting: true, retry_after: 15 },
        )
      : new ApiError(
          503,
          "service_unavailable",
          "Uploads are temporarily unavailable; try again shortly",
          { reason: "moderation_unavailable", retry_after: 30 },
        );
  }

  /** Whether an error answer carries the services' JSON error envelope (else it is the platform's own page). */
  private async enveloped(res: Response): Promise<boolean> {
    try {
      const body = (await res.clone().json()) as { error?: unknown };
      return typeof body?.error === "object" && body.error !== null;
    } catch {
      return false;
    }
  }

  /** The gate's envelope as an ApiError when it says this file can never pass; else undefined (an outage). */
  private async fileRefusal(res: Response): Promise<ApiError | undefined> {
    const codes = FILE_REFUSALS[res.status];
    if (!codes) return undefined;
    try {
      const { error } = (await res.json()) as {
        error?: { code?: unknown; message?: unknown; details?: unknown };
      };
      if (
        typeof error?.code !== "string" ||
        !codes.has(error.code) ||
        typeof error.message !== "string"
      )
        return undefined;
      const details =
        error.details && typeof error.details === "object"
          ? (error.details as Record<string, unknown>)
          : {};
      return new ApiError(res.status, error.code, error.message, details);
    } catch {
      return undefined;
    }
  }
}
