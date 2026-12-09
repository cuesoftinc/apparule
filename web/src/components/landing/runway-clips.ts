// The shape of a runway walk clip and its files. Each walk is a silent, AI
// human model walking one fashion week's runway, scrubbed by the scroll. To add
// a walk, run `make runway-scrub RUNWAY_SRC=<clip>
// RUNWAY_OUT=public/landing/events/<id>-walk` (it writes the four scrub files
// and `<id>-walk-first.avif`, the poster) and add its show in runway-events.ts.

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
