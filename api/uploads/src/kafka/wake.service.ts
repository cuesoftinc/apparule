import { Inject, Injectable, Logger } from "@nestjs/common";
import { googleIdToken } from "../auth/id-token";
import { CONFIG, type Config } from "../config/config";

/** The upload waits at most this long; common finishes its settle regardless and its next pass catches up. */
const SETTLE_TIMEOUT_MS = 30_000;
/**
 * An accepted upload waits only this long: common answers a settle only after it has also settled again the
 * other services it is still waiting on (up to 25 s when one of them is down or cold), while the apps poll the
 * batch, which is ready as soon as common's first round has run. Above the 10 s connect timeout, so a timeout
 * still means the request was sent.
 */
export const ACCEPTED_SETTLE_WAIT_MS = 12_000;

/**
 * Settles api/common after an upload event is sent (scale to zero,
 * shared-messaging.md). Cloud Run gives common CPU only while it serves a
 * request (S-14), so POST /internal/settle is the call that makes its
 * consumer read the message and publish what that causes. Awaited inside the
 * upload request, because this service's CPU is only allocated while a
 * request runs. Best-effort: a missed settle leaves the message in Kafka, and
 * common's next captures pass settles it. A call that was sent and got no
 * answer in time is dispatched, not failed: common finishes it.
 */
@Injectable()
export class WakeService {
  private readonly logger = new Logger(WakeService.name);
  private readonly base: string;
  private readonly onCloudRun: boolean;

  constructor(@Inject(CONFIG) config: Config) {
    this.base = config.wakeCommonUrl.replace(/\/+$/, "");
    this.onCloudRun = config.onCloudRun;
  }

  async common(
    reason: string,
    waitMs: number = SETTLE_TIMEOUT_MS,
  ): Promise<void> {
    // No URL: compose and Helm run common all the time.
    if (!this.base) return;
    const target = new URL(this.base).host;
    let requestStarted = false;
    try {
      const headers: Record<string, string> = {};
      if (this.onCloudRun) {
        headers.Authorization = `Bearer ${await googleIdToken(this.base)}`;
      }
      requestStarted = true;
      const res = await fetch(`${this.base}/internal/settle`, {
        method: "POST",
        headers,
        signal: AbortSignal.timeout(waitMs),
      });
      if (!res.ok) throw new Error(`status ${res.status}`);
      const answer = (await res.json().catch(() => ({}))) as {
        caught_up?: boolean;
      };
      this.logger.log({
        message: "settled service",
        step: "settle",
        target,
        reason,
        caught_up: answer.caught_up ?? false,
      });
    } catch (error) {
      // The connect timeout (10 s) is shorter than ours, so a TimeoutError on the settle call means the request was
      // sent; a TimeoutError from the ID token fetch means nothing was sent.
      if (requestStarted && (error as Error).name === "TimeoutError") {
        this.logger.log({
          message: "settle dispatched; common finishes it",
          step: "settle",
          target,
          reason,
        });
        return;
      }
      this.logger.warn({
        message: "settle failed",
        step: "settle",
        target,
        reason,
        error: (error as Error).message,
      });
    }
  }
}
