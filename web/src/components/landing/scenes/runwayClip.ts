// The runway walker's frame source, loaded the first time scene 3 is shown.
// A frame is drawn from the video onto a 2D canvas and the canvas is the
// texture: a 2D draw keeps the clip's alpha where a WebGL video upload does
// not (WebKit uploads the HEVC clip with its alpha plane dropped, a black slab
// round her). The video is tried in the order HEVC with alpha (Safari), VP9
// with alpha; a source whose first drawn frame has no alpha, or that fails, is
// dropped for the next, and with none left the matted still frame is shown
// instead of a box.
import { CanvasTexture, LinearFilter, SRGBColorSpace } from "three";
import { clipHasAlpha, clipHasFigure } from "@/lib/clip-alpha";

export const RUNWAY_CLIP = {
  mov: "/landing/runway/walker.mov",
  webm: "/landing/runway/walker.webm",
  still: "/landing/runway/walker-still.webp",
} as const;
// Between repaint attempts while a draw has come out empty, and how many are made.
const RETRY_MS = 100;
const RETRY_LIMIT = 400;

export function clipSources(userAgent: string): string[] {
  const safari = /^((?!chrome|android).)*safari/i.test(userAgent);
  return safari ? [RUNWAY_CLIP.mov, RUNWAY_CLIP.webm] : [RUNWAY_CLIP.webm];
}

export interface RunwayClip {
  texture: CanvasTexture;
  /** A frame carrying her has been drawn onto the texture. */
  readonly ready: boolean;
  /** No source has alpha: the texture holds the still frame and seeking does nothing. */
  readonly still: boolean;
  seek(seconds: number): void;
  dispose(): void;
}

export function createRunwayClip(onFrame: () => void): RunwayClip {
  const sources = clipSources(navigator.userAgent);
  const video = document.createElement("video");
  video.muted = true;
  video.playsInline = true;
  video.preload = "auto";
  video.crossOrigin = "anonymous";
  video.setAttribute("aria-hidden", "true");
  // Attached and transparent, never detached, display none or visibility hidden:
  // WebKit on Linux presents no frame of a video that is not rendered.
  Object.assign(video.style, {
    position: "fixed",
    left: "0",
    top: "0",
    width: "1px",
    height: "1px",
    opacity: "0",
    pointerEvents: "none",
  });
  document.body.appendChild(video);

  const canvas = document.createElement("canvas");
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.minFilter = LinearFilter;
  texture.magFilter = LinearFilter;
  texture.generateMipmaps = false;

  let index = 0;
  // The first drawn frame of a source is read for alpha before it is shown or seeked.
  let probing = true;
  let ready = false;
  let still = false;
  let stopped = false;
  // Where the scene last asked to be, held through the probe and applied after it.
  let wanted = 0;
  let retries = 0;
  let retryTimer = 0;
  let frameWatch = false;

  const show = () => {
    ready = true;
    texture.needsUpdate = true;
    onFrame();
  };

  const showStill = () => {
    still = true;
    ready = false;
    video.removeAttribute("src");
    video.load();
    const image = new Image();
    image.crossOrigin = "anonymous";
    image.onload = () => {
      if (stopped || !ctx) return;
      canvas.width = image.naturalWidth;
      canvas.height = image.naturalHeight;
      ctx.globalCompositeOperation = "copy";
      ctx.drawImage(image, 0, 0);
      show();
    };
    image.src = RUNWAY_CLIP.still;
  };

  const next = () => {
    index += 1;
    retries = 0;
    probing = true;
    ready = false;
    if (index >= sources.length) {
      showStill();
      return;
    }
    video.src = sources[index];
    video.load();
  };

  const paint = (): boolean => {
    if (stopped || still || !ctx) return true;
    if (video.readyState < 2 || !video.videoWidth) return false;
    if (
      canvas.width !== video.videoWidth ||
      canvas.height !== video.videoHeight
    ) {
      canvas.width = video.videoWidth;
      canvas.height = video.videoHeight;
    }
    // Cleared first: a draw that lands nothing (frame not yet presented) must not leave the last source's pixels to be read.
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.globalCompositeOperation = "copy";
    ctx.drawImage(video, 0, 0);
    if (!clipHasFigure(ctx, canvas.width, canvas.height)) return false;
    if (probing) {
      if (!clipHasAlpha(ctx, canvas.width, canvas.height)) {
        next();
        return true;
      }
      probing = false;
      if (Math.abs(video.currentTime - wanted) > 0.01) {
        video.currentTime = wanted;
        return true;
      }
    }
    show();
    return true;
  };

  // A browser presents the frame of a paused clip after its events: a draw that
  // comes out empty is repeated on every presented frame and on a timer.
  const watch = () => {
    if (stopped || still) return;
    if (!retryTimer && retries < RETRY_LIMIT) {
      retries += 1;
      retryTimer = window.setTimeout(() => {
        retryTimer = 0;
        if (!paint()) watch();
      }, RETRY_MS);
    }
    if (!frameWatch && "requestVideoFrameCallback" in video) {
      frameWatch = true;
      video.requestVideoFrameCallback(() => {
        frameWatch = false;
        if (!paint()) watch();
      });
    }
  };

  const draw = () => {
    retries = 0;
    if (!paint()) watch();
  };
  const fail = () => {
    if (!stopped && !still) next();
  };

  video.addEventListener("loadeddata", draw);
  video.addEventListener("canplay", draw);
  video.addEventListener("seeked", draw);
  video.addEventListener("error", fail);
  video.src = sources[index];
  video.load();

  return {
    texture,
    get ready() {
      return ready;
    },
    get still() {
      return still;
    },
    seek(seconds: number) {
      wanted = seconds;
      if (still || probing) return;
      if (Math.abs(video.currentTime - seconds) > 0.01)
        video.currentTime = seconds;
    },
    dispose() {
      stopped = true;
      if (retryTimer) window.clearTimeout(retryTimer);
      video.removeEventListener("loadeddata", draw);
      video.removeEventListener("canplay", draw);
      video.removeEventListener("seeked", draw);
      video.removeEventListener("error", fail);
      video.removeAttribute("src");
      video.load();
      video.remove();
      texture.dispose();
    },
  };
}
