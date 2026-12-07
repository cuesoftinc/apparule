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

const VIDEO_TYPES = ["video/mp4", "video/quicktime", "video/webm"] as const;

/** The allow-listed video type a file declares, or nothing. */
function videoType(file: Blob): (typeof VIDEO_TYPES)[number] | undefined {
  const declared = file.type.split(";")[0]?.trim().toLowerCase();
  return VIDEO_TYPES.find((type) => type === declared);
}

/** A video element over a picked or recorded clip; only a video file plays. */
async function openVideo(
  file: Blob,
): Promise<{ video: HTMLVideoElement; release: () => void }> {
  const type = videoType(file);
  if (!type) throw new Error("The clip could not be read");
  const source = URL.createObjectURL(new Blob([file], { type }));
  const release = () => URL.revokeObjectURL(source);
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
  return { video, release };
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
  const { video, release } = await openVideo(file);
  try {
    const durationMs = Math.round(video.duration * 1000);
    const poster = await frameAt(video, Math.min(100, durationMs / 2), 720);
    return {
      url: URL.createObjectURL(file),
      durationMs,
      posterUrl: URL.createObjectURL(poster),
    };
  } finally {
    release();
  }
}

/** `count` frames spread over the clip, as object URLs (empty when it fails). */
export async function clipFrames(
  file: Blob,
  durationMs: number,
  count: number,
  width = 160,
): Promise<string[]> {
  let opened: Awaited<ReturnType<typeof openVideo>>;
  try {
    opened = await openVideo(file);
  } catch {
    return [];
  }
  try {
    const frames: string[] = [];
    for (let i = 0; i < count; i += 1) {
      const at = ((i + 0.5) / count) * durationMs;
      frames.push(URL.createObjectURL(await frameAt(opened.video, at, width)));
    }
    return frames;
  } catch {
    return [];
  } finally {
    opened.release();
  }
}
