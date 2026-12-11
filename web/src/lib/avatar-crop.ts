// The maths and the encoder behind the profile photo's square crop. The
// person moves and scales the photo under a square stage; the stage shows
// the middle of it. The saved picture is that square, drawn at most
// AVATAR_MAX_SIDE px wide and never larger than its own source pixels.

export const AVATAR_MAX_SIDE = 1024;
export const AVATAR_MAX_BYTES = 10 * 1024 * 1024;
export const AVATAR_TYPES = ["image/jpeg", "image/png", "image/webp"];
export const AVATAR_MAX_ZOOM = 4;

/** zoom 1 is the photo just covering the stage; x and y move its centre off the stage centre, in stage px. */
export interface CropView {
  zoom: number;
  x: number;
  y: number;
}

export interface Natural {
  width: number;
  height: number;
}

export interface SquareRequest {
  image: CanvasImageSource;
  /** The square's top left and side, in source pixels. */
  sx: number;
  sy: number;
  side: number;
  /** The side of the picture to write, in pixels. */
  size: number;
}

/** Px of stage per px of photo at zoom 1. */
export function coverScale(natural: Natural, stage: number): number {
  return stage / Math.min(natural.width, natural.height);
}

const clamp = (value: number, min: number, max: number) =>
  Math.min(max, Math.max(min, value));

/** Keeps the zoom in range and the photo covering the whole stage. */
export function clampView(
  view: CropView,
  natural: Natural,
  stage: number,
): CropView {
  const zoom = clamp(view.zoom, 1, AVATAR_MAX_ZOOM);
  const scale = coverScale(natural, stage) * zoom;
  const reachX = Math.max(0, (natural.width * scale - stage) / 2);
  const reachY = Math.max(0, (natural.height * scale - stage) / 2);
  return {
    zoom,
    x: clamp(view.x, -reachX, reachX),
    y: clamp(view.y, -reachY, reachY),
  };
}

/** The part of the source the stage shows, as a square in source pixels. */
export function cropRect(
  view: CropView,
  natural: Natural,
  stage: number,
): { sx: number; sy: number; side: number } {
  const v = clampView(view, natural, stage);
  const scale = coverScale(natural, stage) * v.zoom;
  const side = stage / scale;
  const sx = natural.width / 2 - (stage / 2 + v.x) / scale;
  const sy = natural.height / 2 - (stage / 2 + v.y) / scale;
  return {
    side,
    sx: clamp(sx, 0, natural.width - side),
    sy: clamp(sy, 0, natural.height - side),
  };
}

/** The written side: the square's own pixels, up to the limit, never more (no upscaling). */
export function outputSide(side: number): number {
  return Math.max(1, Math.min(AVATAR_MAX_SIDE, Math.floor(side)));
}

/** Draws the square onto a canvas and returns it as a JPEG. */
export function encodeSquareJpeg(req: SquareRequest): Promise<Blob> {
  const canvas = document.createElement("canvas");
  canvas.width = req.size;
  canvas.height = req.size;
  const context = canvas.getContext("2d");
  if (!context) return Promise.reject(new Error("canvas_unavailable"));
  // A JPEG has no alpha: a transparent PNG would turn black.
  context.fillStyle = "#ffffff";
  context.fillRect(0, 0, req.size, req.size);
  context.imageSmoothingQuality = "high";
  context.drawImage(
    req.image,
    req.sx,
    req.sy,
    req.side,
    req.side,
    0,
    0,
    req.size,
    req.size,
  );
  return new Promise((resolve, reject) => {
    canvas.toBlob(
      (blob) => (blob ? resolve(blob) : reject(new Error("encode_failed"))),
      "image/jpeg",
      0.9,
    );
  });
}
