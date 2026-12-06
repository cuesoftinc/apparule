// Reading a video clip in the browser: its length, a still of it, and a row of
// frames for the trim bar and the cover picker. Everything stays on the device.

export interface Clip {
  url: string;
  durationMs: number;
  /** A still near the start, as an object URL. */
  posterUrl: string;
}

function whenEvent(
  target: HTMLVideoElement,
  event: "loadedmetadata" | "seeked",
): Promise<void> {
  return new Promise((resolve, reject) => {
    const done = () => {
      target.removeEventListener(event, done);
      target.removeEventListener("error", failed);
      resolve();
    };
    const failed = () => {
      target.removeEventListener(event, done);
      target.removeEventListener("error", failed);
      reject(new Error("The clip could not be read"));
    };
    target.addEventListener(event, done);
    target.addEventListener("error", failed);
  });
}

/**
 * The address a clip may be played from: a blob: URL this page made, or a URL
 * on this page's own origin, rebuilt from its parsed parts. Anything else (a
 * javascript: or data: URL, another origin) is refused.
 */
export function localMediaUrl(
  url: string,
  base: string = window.location.href,
): string {
  let parsed: URL;
  let origin: string;
  try {
    parsed = new URL(url, base);
    origin = new URL(base).origin;
  } catch {
    throw new Error("The clip could not be read");
  }
  if (parsed.origin !== origin) throw new Error("The clip could not be read");
  if (parsed.protocol === "blob:") return `blob:${parsed.pathname}`;
  if (parsed.protocol === "http:" || parsed.protocol === "https:")
    return `${parsed.origin}${parsed.pathname}${parsed.search}`;
  throw new Error("The clip could not be read");
}

async function openVideo(url: string): Promise<HTMLVideoElement> {
  const source = localMediaUrl(url);
  const video = document.createElement("video");
  video.muted = true;
  video.playsInline = true;
  video.preload = "auto";
  video.src = source;
  await whenEvent(video, "loadedmetadata");
  // A recording has no length until the end is seen.
  if (!Number.isFinite(video.duration)) {
    video.currentTime = 1e9;
    await whenEvent(video, "seeked");
    video.currentTime = 0;
    await whenEvent(video, "seeked");
  }
  return video;
}

function drawFrame(video: HTMLVideoElement, width: number): Promise<Blob> {
  const canvas = document.createElement("canvas");
  const ratio = (video.videoHeight || 16) / (video.videoWidth || 9);
  canvas.width = width;
  canvas.height = Math.round(width * ratio);
  const context = canvas.getContext("2d");
  if (!context) return Promise.reject(new Error("no canvas"));
  context.drawImage(video, 0, 0, canvas.width, canvas.height);
  return new Promise((resolve, reject) =>
    canvas.toBlob(
      (blob) => (blob ? resolve(blob) : reject(new Error("no frame"))),
      "image/jpeg",
      0.8,
    ),
  );
}

async function frameAt(video: HTMLVideoElement, ms: number, width: number) {
  video.currentTime = Math.max(0, ms / 1000);
  await whenEvent(video, "seeked");
  return drawFrame(video, width);
}

/** The length and a first still of a picked clip. */
export async function readClip(file: File): Promise<Clip> {
  const url = URL.createObjectURL(file);
  try {
    const video = await openVideo(url);
    const durationMs = Math.round(video.duration * 1000);
    const poster = await frameAt(video, Math.min(100, durationMs / 2), 720);
    return { url, durationMs, posterUrl: URL.createObjectURL(poster) };
  } catch (error) {
    URL.revokeObjectURL(url);
    throw error;
  }
}

/** `count` frames spread over the clip, as object URLs (empty when it fails). */
export async function clipFrames(
  url: string,
  durationMs: number,
  count: number,
  width = 160,
): Promise<string[]> {
  try {
    const video = await openVideo(url);
    const frames: string[] = [];
    for (let i = 0; i < count; i += 1) {
      const at = ((i + 0.5) / count) * durationMs;
      frames.push(URL.createObjectURL(await frameAt(video, at, width)));
    }
    return frames;
  } catch {
    return [];
  }
}
