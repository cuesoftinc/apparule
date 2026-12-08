import { createHash, randomBytes } from "node:crypto";
import { Injectable, Logger } from "@nestjs/common";
import { Inject } from "@nestjs/common";
import { CONFIG, type Config } from "../config/config";
import { ApiError } from "../errors/api-error";
import { KafkaProducerService } from "../kafka/kafka-producer.service";
import { MODERATION_DECIDED } from "../kafka/topics";
import { WakeService } from "../kafka/wake.service";
import { StorageService, type StoredObject } from "../storage/storage.service";
import type { TicketClaims } from "../ticket/ticket.service";
import { gateKindFor } from "./gate-kind";
import { ModerationClient } from "./moderation.client";
import { RefusalPause, tryAgainIn } from "./refusal-pause";
import type { Verdict } from "./verdict";

/** An image after the gateway's checks, ready to store. */
export interface CleanedImage {
  data: Buffer;
  width: number;
  height: number;
  /** "video" for a clip the gateway re-encoded; the gate then gets the longer timeout. */
  media?: "image" | "video";
  /** The measurement pose this photo is for; a capture refusal names it. */
  pose?: string;
}

/** apparule.moderation.decided's data (api/common/contract). */
export interface DecidedEvent {
  decision_id: string;
  ticket_id: string;
  account_id: string;
  target: { kind: string; id: string };
  gate_kind: Verdict["gate_kind"];
  outcome: Verdict["outcome"];
  reason: Verdict["reason"];
  message: Verdict["message"];
  checks: Verdict["checks"];
  model_version: string;
  policy_version: string;
  index: number | null;
  items: Verdict["items"];
  appeal?: {
    token_sha256: string;
    images: Array<{ object: StoredObject; width: number; height: number }>;
    expires_at: string;
  };
  decided_at: string;
}

const REFUSAL_STATUS = 422;

/**
 * The upload gate (ruling C25, docs/flows/upload-gate.md): asks api/moderation
 * about the cleaned images before anything reaches tmp/, and records every
 * decision for common. A refused upload is never stored, except the copies of
 * an "unsure" one, held in review/ for the person to appeal.
 */
@Injectable()
export class GateService {
  private readonly logger = new Logger(GateService.name);
  private readonly retentionMs: number;
  private readonly pause: RefusalPause;

  constructor(
    @Inject(CONFIG) config: Pick<Config, "moderation">,
    private readonly client: ModerationClient,
    private readonly storage: StorageService,
    private readonly kafka: KafkaProducerService,
    private readonly wake: WakeService,
  ) {
    this.retentionMs = config.moderation.reviewRetentionHours * 3_600_000;
    this.pause = new RefusalPause(
      config.moderation.refusalsPerHour,
      3_600_000,
      config.moderation.refusalPauseMinutes * 60_000,
    );
  }

  /**
   * Throws the typed refusal (after recording it) when the upload may not
   * proceed, and `429 uploads_paused` without asking the gate while the
   * account's refusals pause its uploads; otherwise returns the allowed
   * decision, which the caller records with `record` just before it hands
   * the media to common.
   */
  async enforce(
    ticket: TicketClaims,
    images: CleanedImage[],
  ): Promise<DecidedEvent> {
    const media = images.some((image) => image.media === "video")
      ? "video"
      : "image";
    const kind = gateKindFor(ticket.target.kind, media);
    const paused = this.pause.remaining(ticket.account_id, ticket.iat * 1000);
    if (paused > 0) {
      throw new ApiError(
        429,
        "uploads_paused",
        "Several of your uploads were turned away, so uploads are paused for now. " +
          tryAgainIn(paused),
        { retry_after: Math.ceil(paused / 1000) },
      );
    }

    const verdict = await this.client.check(
      kind,
      images.map((image) => image.data),
      media,
    );
    const event = this.event(ticket, verdict);
    if (verdict.outcome === "allowed") return event;
    const capture = ticket.target.kind === "capture";
    if (capture && verdict.outcome !== "refused_unsafe") {
      // Safety only is never unsure: a measurement photo is never held for staff.
      this.logger.error({
        message: "the gate answered a capture with a fashion outcome; refused",
        step: "moderate",
        ticket: ticket.jti,
        outcome: verdict.outcome,
      });
      throw new ApiError(
        503,
        "service_unavailable",
        "Uploads are temporarily unavailable; try again shortly",
        { reason: "moderation_unavailable", retry_after: 30 },
      );
    }

    let appealToken: string | undefined;
    if (verdict.outcome === "refused_unsure") {
      appealToken = randomBytes(32).toString("base64url");
      event.appeal = await this.hold(ticket, verdict, images, appealToken);
    }
    await this.record(event);
    this.pause.refused(ticket.account_id);
    // The person may tap Ask for Review at once: common must have the appeal.
    if (appealToken) await this.wake.common(MODERATION_DECIDED);

    this.logger.log({
      message: "upload refused by the gate; nothing stored",
      step: "moderate",
      ticket: ticket.jti,
      decision: verdict.decision_id,
      outcome: verdict.outcome,
      reason: verdict.reason,
    });
    throw new ApiError(
      REFUSAL_STATUS,
      verdict.outcome,
      verdict.message ?? "This upload can't be accepted",
      {
        outcome: verdict.outcome,
        index: verdict.index,
        decision_id: verdict.decision_id,
        ...(appealToken ? { appeal_token: appealToken } : {}),
        ...(capture && verdict.index !== null && images[verdict.index]?.pose
          ? { pose: images[verdict.index].pose }
          : {}),
      },
    );
  }

  /** Publishes the decision for common's audit record. */
  async record(event: DecidedEvent): Promise<void> {
    try {
      await this.kafka.send(MODERATION_DECIDED, event.target.id, event);
    } catch (error) {
      this.logger.error({
        message: "kafka publish failed",
        ticket: event.ticket_id,
        error: (error as Error).message,
      });
      throw new ApiError(
        503,
        "service_unavailable",
        "Uploads are temporarily unavailable; try again shortly",
        { reason: "queue_unavailable", retry_after: 30 },
      );
    }
  }

  /** Copies of an unsure upload, kept until review_retention_hours for an appeal. */
  private async hold(
    ticket: TicketClaims,
    verdict: Verdict,
    images: CleanedImage[],
    token: string,
  ): Promise<NonNullable<DecidedEvent["appeal"]>> {
    try {
      const held = [];
      for (const [index, image] of images.entries()) {
        const object = await this.storage.store(
          this.storage.reviewKey(
            ticket.target.kind,
            ticket.target.id,
            verdict.decision_id,
            index,
            image.media === "video" ? "mp4" : "jpg",
          ),
          image.data,
          image.media === "video" ? "video/mp4" : "image/jpeg",
          createHash("sha256").update(image.data).digest("hex"),
        );
        held.push({ object, width: image.width, height: image.height });
      }
      return {
        token_sha256: createHash("sha256").update(token).digest("hex"),
        images: held,
        expires_at: new Date(Date.now() + this.retentionMs).toISOString(),
      };
    } catch (error) {
      this.logger.error({
        message: "review copies not stored",
        ticket: ticket.jti,
        error: (error as Error).message,
      });
      throw new ApiError(
        503,
        "service_unavailable",
        "Uploads are temporarily unavailable; try again shortly",
        { reason: "storage_unavailable", retry_after: 30 },
      );
    }
  }

  private event(ticket: TicketClaims, verdict: Verdict): DecidedEvent {
    return {
      decision_id: verdict.decision_id,
      ticket_id: ticket.jti,
      account_id: ticket.account_id,
      target: ticket.target,
      gate_kind: verdict.gate_kind,
      outcome: verdict.outcome,
      reason: verdict.reason,
      message: verdict.message,
      checks: verdict.checks,
      model_version: verdict.model_version,
      policy_version: verdict.policy_version,
      index: verdict.index,
      items: verdict.items,
      decided_at: new Date().toISOString(),
    };
  }
}
