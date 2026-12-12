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

/** Portrait files by width: at or under 480 device pixels takes the 480 files, wider the 720 files (the portrait crops are built at 480 and 720 wide only). */
export const SCRUB_SMALL_PX = 480;
export const SCRUB_MEDIUM_PX = 720;

function file(clip: RunwayClip, size: number, webm: boolean): string {
  return revised(`${clip.dir}/${clip.id}-${size}.${webm ? "webm" : "mp4"}`);
}

/** The portrait clip's file for the video's width in device pixels and a container: WebM where the browser plays it, else MP4. */
export function scrubSrc(clip: RunwayClip, px: number, webm: boolean): string {
  return file(clip, px <= SCRUB_SMALL_PX ? 480 : 720, webm);
}

/** A wide walk at or under this many device pixels across takes the 720p files (the masters are 1280 wide), a wider one the 1080p files. */
export const WIDE_SMALL_PX = 1280;

/** The wide clip's file for the video's width in device pixels and a container: `<id>-<720|1080>.<mp4|webm>` under `dir`. */
export function wideSrc(clip: RunwayClip, px: number, webm: boolean): string {
  return file(clip, px > WIDE_SMALL_PX && clip.native1080 ? 1080 : 720, webm);
}

/**
 * The file a portrait stage plays. Past 720 device pixels across, a show with a native 1080p master plays its
 * wide 1080p walk, centre-cropped by `object-fit: cover` to the same 9:16 picture the portrait crop is; the
 * portrait crops themselves stop at 720 wide.
 */
export function portraitSrc(
  clip: RunwayClip,
  wide: RunwayClip,
  px: number,
  webm: boolean,
): string {
  return px > SCRUB_MEDIUM_PX && clip.native1080 && wide.native1080
    ? file(wide, 1080, webm)
    : scrubSrc(clip, px, webm);
}
