import { createHash } from "node:crypto";
import { Inject, Injectable, Logger } from "@nestjs/common";
import sharp from "sharp";
import { assertVideoAvailable } from "../capability/capability";
import { CONFIG, type Config } from "../config/config";
import { ApiError } from "../errors/api-error";
import { detect } from "../filetype/filetype";
import { KafkaProducerService } from "../kafka/kafka-producer.service";
import { CAPTURE_UPLOADED, MEDIA_UPLOADED } from "../kafka/topics";
import { ACCEPTED_SETTLE_WAIT_MS, WakeService } from "../kafka/wake.service";
import { VIDEO_TARGETS } from "../moderation/gate-kind";
import { GateService } from "../moderation/gate.service";
import { StorageService, type StoredObject } from "../storage/storage.service";
import type { Pose, TargetKind, TicketClaims } from "../ticket/ticket.service";
import { detectVideoContainer } from "../video/container";
import { storePicture } from "./image-variants";
import {
  type ClipEdit,
  DEFAULT_VIDEO_LIMITS,
  REEL_VIDEO_LIMITS,
  normaliseVideo,
  type NormalisedVideo,
} from "../video/normalise-video";
import type { UploadedImage } from "./ticket-upload.interceptor";

/** A story clip is at most 15 s whatever the general limit (D67). */
const STORY_VIDEO_SECONDS = 15;

/** Clients compress to 2048 px on the long edge (flows/vault.md §1); the server re-checks. */
export const MAX_IMAGE_EDGE = 2048;
/** Decoded-size bound, so a small file cannot expand past the instance's memory. */
export const MAX_INPUT_PIXELS = 50_000_000;
const JPEG_QUALITY = 90;

export interface UploadAccepted {
  target: { kind: TargetKind; id: string };
  status: "processing" | "received";
  count?: number;
}

interface CleanImage {
  data: Buffer;
  width: number;
  height: number;
  /** "video" for a clip the gateway re-encoded. */
  media?: "image" | "video";
}

interface VideoRef {
  object: StoredObject;
  width: number;
  height: number;
  duration_ms: number;
  poster: StoredObject;
}

interface ImageRef {
  object: StoredObject;
  width: number;
  height: number;
}

@Injectable()
export class UploadService {
  private readonly logger = new Logger(UploadService.name);

  constructor(
    private readonly storage: StorageService,
    private readonly kafka: KafkaProducerService,
    private readonly wake: WakeService,
    private readonly gate: GateService,
    @Inject(CONFIG)
    private readonly config: Pick<Config, "video" | "capabilities">,
  ) {}

  async accept(
    ticket: TicketClaims,
    images: UploadedImage[],
    edit: ClipEdit = {},
    cover?: Express.Multer.File,
  ): Promise<UploadAccepted> {
    const clip = this.clipOf(ticket, images);
    if (clip) {
      assertVideoAvailable(this.config, ticket.target.kind);
      return this.acceptVideo(ticket, clip, edit, cover);
    }
    if (cover)
      throw new ApiError(
        422,
        "validation_failed",
        "A cover picture goes with a video",
      );

    // Check and clean every image before storing any: a bad side photo must
    // not leave a front photo behind in tmp/.
    const clean: Array<{ image: UploadedImage; result: CleanImage }> = [];
    for (const image of images) {
      if (!detect(image.file.buffer)) {
        throw new ApiError(
          415,
          "unsupported_type",
          "Upload a JPEG, PNG, WebP or HEIC photo",
          detailsFor(image),
        );
      }
      clean.push({ image, result: await cleanImage(image) });
    }

    // The upload gate (ruling C25) answers before a byte is stored: a refusal
    // throws here, and nothing reaches tmp/. Measurement photos get safety only.
    const decision = await this.gate.enforce(
      ticket,
      clean.map(({ image, result }) => ({ ...result, pose: image.pose })),
    );

    const refs: Array<{ image: UploadedImage; ref: ImageRef }> = [];
    try {
      for (const { image, result } of clean) {
        const key = this.storage.tmpKey(
          ticket.target.kind,
          ticket.target.id,
          ticket.jti,
          image.pose ?? String(refs.length),
        );
        const object = await storePicture(
          this.storage,
          ticket.target.kind,
          key,
          result,
        );
        refs.push({
          image,
          ref: { object, width: result.width, height: result.height },
        });
      }
    } catch (error) {
      this.logger.error({
        message: "storage write failed",
        ticket: ticket.jti,
        error: (error as Error).message,
      });
      throw unavailable("storage_unavailable");
    }

    const capture = ticket.target.kind === "capture";
    await this.gate.record(decision);
    try {
      if (capture) {
        await this.kafka.send(CAPTURE_UPLOADED, ticket.target.id, {
          ticket_id: ticket.jti,
          account_id: ticket.account_id,
          session_id: ticket.target.id,
          poses: Object.fromEntries(
            refs.map(({ image, ref }) => [image.pose as Pose, ref]),
          ),
        });
      } else {
        await this.kafka.send(MEDIA_UPLOADED, ticket.target.id, {
          ticket_id: ticket.jti,
          account_id: ticket.account_id,
          target: ticket.target,
          images: refs.map(({ ref }) => ref),
        });
      }
    } catch (error) {
      // The images stay in tmp/; the bucket's 24 h lifecycle rule removes them.
      this.logger.error({
        message: "kafka publish failed",
        ticket: ticket.jti,
        error: (error as Error).message,
      });
      throw unavailable("queue_unavailable");
    }
    await this.wake.common(
      capture ? CAPTURE_UPLOADED : MEDIA_UPLOADED,
      ACCEPTED_SETTLE_WAIT_MS,
    );

    this.logger.log({
      message: "upload accepted; stored in tmp/ and handed to common",
      step: capture ? "capture.uploaded" : "media.uploaded",
      ticket: ticket.jti,
      target: ticket.target.kind,
      target_id: ticket.target.id,
      images: refs.length,
      bytes: refs.reduce((sum, { ref }) => sum + ref.object.size, 0),
    });
    return capture
      ? { target: ticket.target, status: "processing" }
      : { target: ticket.target, status: "received", count: refs.length };
  }

  /**
   * A clip is the one file of a story, Reel or ad creative ticket whose bytes
   * are a video container, never an image; a Reel takes nothing else.
   */
  private clipOf(
    ticket: TicketClaims,
    images: UploadedImage[],
  ): UploadedImage | null {
    const kind = ticket.target.kind;
    const clips = images.filter(
      (image) =>
        !detect(image.file.buffer) && detectVideoContainer(image.file.buffer),
    );
    if (clips.length > 0) {
      if (!VIDEO_TARGETS.has(kind) || images.length !== 1)
        throw new ApiError(
          415,
          "unsupported_type",
          "Upload a JPEG, PNG, WebP or HEIC photo",
          detailsFor(clips[0]),
        );
      return clips[0];
    }
    if (kind === "reel" && images.length > 0)
      throw new ApiError(
        415,
        "unsupported_type",
        "Upload an MP4, MOV or WebM video",
        detailsFor(images[0]),
      );
    return null;
  }

  /**
   * Re-encode the clip in the sandbox, judge it as a video, then store the
   * clip and its poster in tmp/ and hand both to common (media.uploaded with
   * `video`).
   */
  private async acceptVideo(
    ticket: TicketClaims,
    clip: UploadedImage,
    edit: ClipEdit,
    coverFile?: Express.Multer.File,
  ): Promise<UploadAccepted> {
    const maxSeconds = Math.min(
      this.config.video.maxSeconds,
      ticket.target.kind === "story"
        ? STORY_VIDEO_SECONDS
        : this.config.video.maxSeconds,
    );
    // A Reel's clip is the source of its HLS ladder; anything else is served as it is.
    const limits =
      ticket.target.kind === "reel" ? REEL_VIDEO_LIMITS : DEFAULT_VIDEO_LIMITS;
    const video = await normaliseVideo(
      clip.file.buffer,
      { ...limits, maxSeconds: Math.min(maxSeconds, limits.maxSeconds) },
      undefined,
      edit,
    );
    const frame = await cleanImage({
      ...clip,
      file: { ...clip.file, buffer: video.poster },
    });
    // A picture the person chose as the cover is judged like any other photo and replaces the still.
    const cover = coverFile ? await this.coverOf(coverFile) : null;
    const decision = await this.gate.enforce(ticket, [
      {
        data: video.silent,
        width: frame.width,
        height: frame.height,
        media: "video",
      },
    ]);
    const coverDecision = cover
      ? await this.gate.enforce(ticket, [cover])
      : null;

    const ref = await this.storeVideo(ticket, video, frame, cover ?? frame);
    await this.gate.record(decision);
    if (coverDecision) await this.gate.record(coverDecision);
    try {
      await this.kafka.send(MEDIA_UPLOADED, ticket.target.id, {
        ticket_id: ticket.jti,
        account_id: ticket.account_id,
        target: ticket.target,
        video: ref,
      });
    } catch (error) {
      this.logger.error({
        message: "kafka publish failed",
        ticket: ticket.jti,
        error: (error as Error).message,
      });
      throw unavailable("queue_unavailable");
    }
    await this.wake.common(MEDIA_UPLOADED, ACCEPTED_SETTLE_WAIT_MS);
    this.logger.log({
      message: "video accepted; stored in tmp/ and handed to common",
      step: "media.uploaded",
      ticket: ticket.jti,
      target: ticket.target.kind,
      target_id: ticket.target.id,
      seconds: video.seconds,
      bytes: ref.object.size,
    });
    return { target: ticket.target, status: "received", count: 1 };
  }

  private async coverOf(file: Express.Multer.File): Promise<CleanImage> {
    if (!detect(file.buffer))
      throw new ApiError(
        415,
        "unsupported_type",
        "Upload a JPEG, PNG, WebP or HEIC photo",
        { field: "cover" },
      );
    return cleanImage({ field: "cover", file });
  }

  private async storeVideo(
    ticket: TicketClaims,
    video: NormalisedVideo,
    frame: CleanImage,
    poster: CleanImage,
  ): Promise<VideoRef> {
    try {
      const object = await this.storage.store(
        this.storage.tmpKey(
          ticket.target.kind,
          ticket.target.id,
          ticket.jti,
          "0",
          "mp4",
        ),
        video.data,
        "video/mp4",
        createHash("sha256").update(video.data).digest("hex"),
      );
      const still = await this.storage.store(
        this.storage.tmpKey(
          ticket.target.kind,
          ticket.target.id,
          ticket.jti,
          "poster",
        ),
        poster.data,
        "image/jpeg",
        createHash("sha256").update(poster.data).digest("hex"),
      );
      return {
        object,
        width: frame.width,
        height: frame.height,
        duration_ms: Math.max(1, Math.round(video.seconds * 1000)),
        poster: still,
      };
    } catch (error) {
      this.logger.error({
        message: "storage write failed",
        ticket: ticket.jti,
        error: (error as Error).message,
      });
      throw unavailable("storage_unavailable");
    }
  }
}

/**
 * Decode, apply the EXIF orientation, drop every metadata block (EXIF, GPS,
 * XMP, ICC) and re-encode as JPEG at <= 2048 px. sharp writes no metadata
 * unless asked to, so the stored image carries none (system-design.md §8).
 */
export const cleanImage = async (image: UploadedImage): Promise<CleanImage> => {
  try {
    const { data, info } = await sharp(image.file.buffer, {
      failOn: "error",
      limitInputPixels: MAX_INPUT_PIXELS,
    })
      .rotate()
      .resize({
        width: MAX_IMAGE_EDGE,
        height: MAX_IMAGE_EDGE,
        fit: "inside",
        withoutEnlargement: true,
      })
      .jpeg({ quality: JPEG_QUALITY, mozjpeg: true })
      .toBuffer({ resolveWithObject: true });
    return { data, width: info.width, height: info.height };
  } catch {
    throw new ApiError(
      422,
      "undecodable_image",
      "That image couldn't be read — try another photo",
      detailsFor(image),
    );
  }
};

const detailsFor = (image: UploadedImage): Record<string, unknown> =>
  image.pose ? { pose: image.pose } : { field: image.field };

const unavailable = (code: string) =>
  new ApiError(
    503,
    "service_unavailable",
    "Uploads are temporarily unavailable; try again shortly",
    { reason: code, retry_after: 30 },
  );
