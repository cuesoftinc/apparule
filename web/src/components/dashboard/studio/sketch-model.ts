import { N_ } from "@/i18n/marker";
// The sketch pad's drawing model: strokes in a fixed 1024 x 1280 space, drawn
// onto any 2D canvas and exported as one PNG for the sketch upload.

export const SKETCH_WIDTH = 1024;
export const SKETCH_HEIGHT = 1280;

export interface Stroke {
  colour: string;
  width: number;
  points: [number, number][];
}

/** Ink colours, soft on white: ink, red, blue, green, gold, violet. */
export const SKETCH_COLOURS = [
  "#26262B",
  "#C95A4B",
  "#4F7FC4",
  "#4E9A72",
  "#C9A04B",
  "#8A6AC4",
] as const;

export const SKETCH_WIDTHS = [
  { id: "fine", label: N_("Fine"), px: 3 },
  { id: "medium", label: N_("Medium"), px: 7 },
  { id: "bold", label: N_("Bold"), px: 14 },
] as const;

type Ctx = Pick<
  CanvasRenderingContext2D,
  | "fillStyle"
  | "strokeStyle"
  | "lineWidth"
  | "lineCap"
  | "lineJoin"
  | "fillRect"
  | "beginPath"
  | "moveTo"
  | "lineTo"
  | "stroke"
  | "arc"
  | "fill"
>;

/** White paper, then every stroke; a single point is a dot. */
export function drawStrokes(ctx: Ctx, strokes: readonly Stroke[]): void {
  ctx.fillStyle = "#ffffff";
  ctx.fillRect(0, 0, SKETCH_WIDTH, SKETCH_HEIGHT);
  for (const stroke of strokes) {
    const [first, ...rest] = stroke.points;
    if (!first) continue;
    ctx.strokeStyle = stroke.colour;
    ctx.fillStyle = stroke.colour;
    ctx.lineWidth = stroke.width;
    ctx.lineCap = "round";
    ctx.lineJoin = "round";
    if (rest.length === 0) {
      ctx.beginPath();
      ctx.arc(first[0], first[1], stroke.width / 2, 0, Math.PI * 2);
      ctx.fill();
      continue;
    }
    ctx.beginPath();
    ctx.moveTo(first[0], first[1]);
    for (const [x, y] of rest) ctx.lineTo(x, y);
    ctx.stroke();
  }
}

export const undoStroke = (strokes: readonly Stroke[]): Stroke[] =>
  strokes.slice(0, -1);

/** Maps a pointer position on the displayed canvas into sketch space. */
export function toSketchPoint(
  clientX: number,
  clientY: number,
  rect: { left: number; top: number; width: number; height: number },
): [number, number] {
  const x = ((clientX - rect.left) / rect.width) * SKETCH_WIDTH;
  const y = ((clientY - rect.top) / rect.height) * SKETCH_HEIGHT;
  return [
    Math.min(SKETCH_WIDTH, Math.max(0, x)),
    Math.min(SKETCH_HEIGHT, Math.max(0, y)),
  ];
}

export interface PngCanvas {
  width: number;
  height: number;
  getContext(kind: "2d"): Ctx | null;
  toBlob(done: (blob: Blob | null) => void, type: string): void;
}

const browserCanvas = (): PngCanvas =>
  document.createElement("canvas") as unknown as PngCanvas;

/** The strokes as one PNG file. */
export function strokesToPng(
  strokes: readonly Stroke[],
  makeCanvas: () => PngCanvas = browserCanvas,
): Promise<File> {
  return new Promise((resolve, reject) => {
    const canvas = makeCanvas();
    canvas.width = SKETCH_WIDTH;
    canvas.height = SKETCH_HEIGHT;
    const ctx = canvas.getContext("2d");
    if (!ctx) return reject(new Error("The sketch could not be drawn"));
    drawStrokes(ctx, strokes);
    canvas.toBlob((blob) => {
      if (!blob) return reject(new Error("The sketch could not be saved"));
      resolve(new File([blob], "sketch.png", { type: "image/png" }));
    }, "image/png");
  });
}
