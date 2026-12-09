// The Runway Walk clips of See It First: the one place a walk is named. Each
// is a silent, AI human model walking one fashion week's runway, scrubbed by
// the scroll. To add a walk, drop the clip's source in public/landing/runway,
// run `make runway-scrub RUNWAY_SRC=<clip> RUNWAY_OUT=<folder>/<id>`, put its
// first frame beside it as the poster and add one entry here; the scene plays
// the entry named by RUNWAY_SCENE_CLIP.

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

export const RUNWAY_CLIPS: readonly RunwayClip[] = [
  {
    id: "runway-scrub",
    dir: "/landing/runway",
    fashionWeek: "Fashion Week",
    poster: "/landing/runway/runway-first.avif",
    aspect: 720 / 1280,
    seconds: 10,
  },
];

/** The clip the Runway Walk scene scrubs. */
export const RUNWAY_SCENE_CLIP: RunwayClip = RUNWAY_CLIPS[0];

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
