import { createHash, randomBytes } from "node:crypto";
import { Injectable, Logger } from "@nestjs/common";
import { Inject } from "@nestjs/common";
import { CONFIG, type Config } from "../config/config";
import { ApiError } from "../errors/api-error";
import { BUS_PRODUCER, type BusProducer } from "../kafka/bus-producer";
import { MODERATION_DECIDED } from "../kafka/topics";
import { WakeService } from "../kafka/wake.service";
import { StorageService, type StoredObject } from "../storage/storage.service";
import { storePicture } from "../upload/image-variants";
import type { TicketClaims } from "../ticket/ticket.service";
import { GateAdmission } from "./gate-admission";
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

const moderationUnavailable = () =>
  new ApiError(
    503,
    "service_unavailable",
    "Uploads are temporarily unavailable; try again shortly",
    { reason: "moderation_unavailable", retry_after: 30 },
  );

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
  private readonly admission: GateAdmission;
  private readonly timeoutMs: number;
  private readonly videoTimeoutMs: number;
  private readonly startWaitMs: number;

  constructor(
    @Inject(CONFIG) config: Pick<Config, "moderation">,
    private readonly client: ModerationClient,
    private readonly storage: StorageService,
    @Inject(BUS_PRODUCER) private readonly bus: BusProducer,
    private readonly wake: WakeService,
  ) {
    this.retentionMs = config.moderation.reviewRetentionHours * 3_600_000;
    this.pause = new RefusalPause(
      config.moderation.refusalsPerHour,
      3_600_000,
      config.moderation.refusalPauseMinutes * 60_000,
    );
    this.admission = new GateAdmission((account) => this.pause.slots(account));
    this.timeoutMs = config.moderation.timeoutMs;
    this.videoTimeoutMs = config.moderation.videoTimeoutMs;
    this.startWaitMs = config.moderation.startWaitMs ?? 0;
  }

  /**
   * Throws the typed refusal (after recording it) when the upload may not
   * proceed, and `429 uploads_paused` without asking the gate while the
   * account's refusals pause its uploads (checked again when its turn at the
   * gate comes); otherwise returns the allowed decision, which the caller
   * records with `record` just before it hands the media to common.
   */
  async enforce(
    ticket: TicketClaims,
    images: CleanedImage[],
  ): Promise<DecidedEvent> {
    const media = images.some((image) => image.media === "video")
      ? "video"
      : "image";
    const kind = gateKindFor(ticket.target.kind, media);
    this.assertNotPaused(ticket);

    // At most `slots` of an account's uploads are at the gate at once, the rest wait inside its timeout; per instance, like the pause.
    // The same deadline carries the wait for a gate that is starting (ModerationClient), so a cold gate is waited out.
    const deadline =
      Date.now() +
      Math.max(
        media === "video" ? this.videoTimeoutMs : this.timeoutMs,
        this.startWaitMs,
      );
    const release = await this.admission.acquire(
      ticket.account_id,
      deadline,
      moderationUnavailable,
    );
    let verdict: Verdict;
    try {
      this.assertNotPaused(ticket);
      verdict = await this.client.check(
        kind,
        images.map((image) => image.data),
        media,
        Math.max(1, deadline - Date.now()),
      );
      // A refusal counts once the gate has answered, whatever is recorded after.
      if (this.countsAsRefusal(ticket, verdict)) {
        this.pause.refused(ticket.account_id);
      }
    } finally {
      release();
    }
    const event = this.event(ticket, verdict);
    if (verdict.outcome === "allowed") return event;
    const capture = ticket.target.kind === "capture";
    if (!this.countsAsRefusal(ticket, verdict)) {
      // Safety only is never unsure: a measurement photo is never held for staff.
      this.logger.error({
        message: "the gate answered a capture with a fashion outcome; refused",
        step: "moderate",
        ticket: ticket.jti,
        outcome: verdict.outcome,
      });
      throw moderationUnavailable();
    }

    let appealToken: string | undefined;
    if (verdict.outcome === "refused_unsure") {
      appealToken = randomBytes(32).toString("base64url");
      event.appeal = await this.hold(ticket, verdict, images, appealToken);
    }
    await this.record(event);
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

  /** `429 uploads_paused` while the account's refusals pause a ticket issued before them. */
  private assertNotPaused(ticket: TicketClaims): void {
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
  }

  /** A refusal common will record; a fashion outcome on a capture becomes a 503 with no record. */
  private countsAsRefusal(ticket: TicketClaims, verdict: Verdict): boolean {
    if (verdict.outcome === "allowed") return false;
    return (
      ticket.target.kind !== "capture" || verdict.outcome === "refused_unsafe"
    );
  }

  /** Publishes the decision for common's audit record. */
  async record(event: DecidedEvent): Promise<void> {
    try {
      await this.bus.send(MODERATION_DECIDED, event.target.id, event);
    } catch (error) {
      this.logger.error({
        message: "bus publish failed",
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
        const key = this.storage.reviewKey(
          ticket.target.kind,
          ticket.target.id,
          verdict.decision_id,
          index,
          image.media === "video" ? "mp4" : "jpg",
        );
        // A picture keeps its ladder, so a copy restored on appeal has it too.
        const object =
          image.media === "video"
            ? await this.storage.store(
                key,
                image.data,
                "video/mp4",
                createHash("sha256").update(image.data).digest("hex"),
              )
            : await storePicture(this.storage, ticket.target.kind, key, image);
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
