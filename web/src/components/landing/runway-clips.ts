// The shape of a runway walk clip and its files. Each walk is a silent, AI
// human model walking one fashion week's runway, scrubbed by the scroll. To add
// a walk, see runway-events.ts: `make runway-scrub` builds the wide files
// (RUNWAY_MODE=wide) and the portrait files (RUNWAY_MODE=crop), which are
// uploaded to the media buckets and named here by their folder and id.

import { revised } from "./media";

export interface RunwayClip {
  /** The files' prefix: `<id>-<1080|720|480>.<mp4|webm>` under `dir`. */
  id: string;
  dir: string;
  /** Where she walks, for the notes on the scene. */
  fashionWeek: string;
  /** The clip's first frame, the poster until the video can show a frame. */
  poster: string;
  /** The poster's and the video's shape, width over height. */
  aspect: number;
  /** The clip's length in seconds, the scrub's range until the file reports its own. */
  seconds: number;
  /** The master is a native 1080p render: only then is a 1080 file served, since a 720p master scaled up adds bytes and no detail. */
  native1080?: boolean;
}

/** Portrait files by width: at or under 480 device pixels takes the 480 files, up to 720 the 720 files, wider the 1080 crops (606 by 1080, a keyframe every 6th frame) of a show with a native 1080p master. */
export const SCRUB_SMALL_PX = 480;
export const SCRUB_MEDIUM_PX = 720;

function file(clip: RunwayClip, size: number, webm: boolean): string {
  return revised(`${clip.dir}/${clip.id}-${size}.${webm ? "webm" : "mp4"}`);
}

/** The portrait clip's file for the video's width in device pixels and a container: WebM where the browser plays it, else MP4. */
export function scrubSrc(clip: RunwayClip, px: number, webm: boolean): string {
  if (px <= SCRUB_SMALL_PX) return file(clip, 480, webm);
  if (px <= SCRUB_MEDIUM_PX || !clip.native1080) return file(clip, 720, webm);
  return file(clip, 1080, webm);
}

/** A wide walk at or under this many device pixels across takes the 720p files (the masters are 1280 wide), a wider one the 1080p files. */
export const WIDE_SMALL_PX = 1280;

/** The wide clip's file for the video's width in device pixels and a container: `<id>-<720|1080>.<mp4|webm>` under `dir`. */
export function wideSrc(clip: RunwayClip, px: number, webm: boolean): string {
  return file(clip, px > WIDE_SMALL_PX && clip.native1080 ? 1080 : 720, webm);
}

/** The 1080 portrait crops are 606 by 1080: a stage wider than that shape (a portrait iPad) shows more of the picture's own pixels from the wide 1080p walk, centre-cropped by `object-fit: cover`. */
export const CROP_1080_ASPECT = 606 / 1080;

/**
 * The file a portrait stage plays, by its width in device pixels and its shape (width over height): up to 720 the
 * portrait crops; wider, the file of a native 1080p show that holds the most pixels across the stage.
 */
export function portraitSrc(
  clip: RunwayClip,
  wide: RunwayClip,
  px: number,
  aspect: number,
  webm: boolean,
): string {
  return px > SCRUB_MEDIUM_PX &&
    aspect > CROP_1080_ASPECT &&
    clip.native1080 &&
    wide.native1080
    ? file(wide, 1080, webm)
    : scrubSrc(clip, px, webm);
}
