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
 * person: the gate fails closed, never open.
 */
@Injectable()
export class ModerationClient {
  private readonly logger = new Logger(ModerationClient.name);
  private readonly base: string;
  private readonly timeoutMs: number;
  private readonly onCloudRun: boolean;

  constructor(
    @Inject(CONFIG)
    config: Pick<Config, "moderation" | "onCloudRun">,
    private readonly contract: ContractService,
  ) {
    this.base = config.moderation.url;
    this.timeoutMs = config.moderation.timeoutMs;
    this.onCloudRun = config.onCloudRun;
  }

  async check(kind: GateKind, files: Buffer[]): Promise<Verdict> {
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
        signal: AbortSignal.timeout(this.timeoutMs),
      });
      if (!res.ok) throw new Error(`status ${res.status}`);
      const verdict = (await res.json()) as Verdict;
      this.contract.validateData("apparule.moderation.verdict", verdict);
      return verdict;
    } catch (error) {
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
}
