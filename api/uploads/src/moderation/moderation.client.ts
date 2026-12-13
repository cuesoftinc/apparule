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
 */
/** The gate answers these while it starts up or is replaced; one more try shortly after usually lands. */
const GATE_STARTING = new Set([502, 503, 504]);
const RETRY_AFTER_MS = 1_500;

class GateStarting extends Error {}

const FILE_REFUSALS: Record<number, ReadonlySet<string>> = {
  413: new Set(["file_too_large"]),
  422: new Set(["undecodable_image", "video_too_long", "video_too_large"]),
};

@Injectable()
export class ModerationClient {
  private readonly logger = new Logger(ModerationClient.name);
  private readonly base: string;
  private readonly timeoutMs: number;
  private readonly videoTimeoutMs: number;
  private readonly onCloudRun: boolean;

  constructor(
    @Inject(CONFIG)
    config: Pick<Config, "moderation" | "onCloudRun">,
    private readonly contract: ContractService,
  ) {
    this.base = config.moderation.url;
    this.timeoutMs = config.moderation.timeoutMs;
    this.videoTimeoutMs = config.moderation.videoTimeoutMs;
    this.onCloudRun = config.onCloudRun;
  }

  /**
   * `media` is "video" when any file is a clip: the gate may then spend up to
   * its whole request deadline decoding and scoring it, so the call waits
   * `videoTimeoutMs`, never less than the gate's own deadline. `budgetMs`
   * is what is left of that wait after the upload queued for its turn; the
   * call never waits longer than it.
   */
  async check(
    kind: GateKind,
    files: Buffer[],
    media: "image" | "video" = "image",
    budgetMs: number = Infinity,
  ): Promise<Verdict> {
    const started = Date.now();
    try {
      return await this.attemptOnce(kind, files, media, budgetMs);
    } catch (first) {
      // A gate that is still starting is tried once more, inside what is left of the wait.
      const left = budgetMs - (Date.now() - started);
      if (!(first instanceof GateStarting) || left <= RETRY_AFTER_MS * 2) {
        return this.refuse(kind, files, started, first);
      }
      this.logger.warn({
        message: "moderation not ready; trying once more",
        step: "moderate",
        kind,
        ms: Date.now() - started,
        error: first.message,
      });
      await new Promise((resolve) => setTimeout(resolve, RETRY_AFTER_MS));
      try {
        return await this.attemptOnce(
          kind,
          files,
          media,
          left - RETRY_AFTER_MS,
        );
      } catch (second) {
        return this.refuse(kind, files, started, second);
      }
    }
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
    const headers: Record<string, string> = {};
    if (this.onCloudRun) {
      headers.Authorization = `Bearer ${await googleIdToken(this.base)}`;
    }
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
      throw GATE_STARTING.has(res.status)
        ? new GateStarting(`status ${res.status}`)
        : new Error(`status ${res.status}`);
    }
    const verdict = (await res.json()) as Verdict;
    this.contract.validateData("apparule.moderation.verdict", verdict);
    return verdict;
  }

  /** Always throws: the gate's own word about the file, else the 503 that fails the upload closed. */
  private refuse(
    kind: GateKind,
    files: Buffer[],
    started: number,
    error: unknown,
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
      error: (error as Error).message,
    });
    throw new ApiError(
      503,
      "service_unavailable",
      "Uploads are temporarily unavailable; try again shortly",
      { reason: "moderation_unavailable", retry_after: 30 },
    );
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
