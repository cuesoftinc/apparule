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
      const res = await fetch(`${this.base}/v1/moderate`, {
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
      if (!res.ok)
        throw (
          (await this.fileRefusal(res)) ?? new Error(`status ${res.status}`)
        );
      const verdict = (await res.json()) as Verdict;
      this.contract.validateData("apparule.moderation.verdict", verdict);
      return verdict;
    } catch (error) {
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
