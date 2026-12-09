// The shape of a runway walk clip and its files. Each walk is a silent, AI
// human model walking one fashion week's runway, scrubbed by the scroll. To add
// a walk, see runway-events.ts: `make runway-scrub` builds the wide files
// (RUNWAY_MODE=wide) and the portrait files (RUNWAY_MODE=crop), which are
// uploaded to the media buckets and named here by their folder and id.

export interface RunwayClip {
  /** The files' prefix: `<id>-<720|480>.<mp4|webm>` under `dir`. */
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
}

/** A video at or under this many device pixels wide takes the 480p files. */
export const SCRUB_SMALL_PX = 480;

/** The clip's file for a width class and a container: WebM where the browser plays it, else MP4. */
export function scrubSrc(
  clip: RunwayClip,
  small: boolean,
  webm: boolean,
): string {
  return `${clip.dir}/${clip.id}-${small ? 480 : 720}.${webm ? "webm" : "mp4"}`;
}

/** A wide walk at or under this many device pixels across takes the 720p files, a larger one the 1080p files. */
export const WIDE_SMALL_PX = 1400;

/** The wide clip's file for a size class and a container: `<id>-<720|1080>.<mp4|webm>` under `dir`. */
export function wideSrc(clip: RunwayClip, big: boolean, webm: boolean): string {
  return `${clip.dir}/${clip.id}-${big ? 1080 : 720}.${webm ? "webm" : "mp4"}`;
}
