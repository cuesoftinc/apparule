// Outline of the person in a photo: the picture is read into a mask against
// its own backdrop, and the mask's outer edge is walked into one closed loop.

export interface Outline {
  /** Loop points as 0..1 across the photo, y down. */
  points: [number, number][];
  /** Where the person's bounding box sits, 0..1 across the photo. */
  box: { x0: number; y0: number; x1: number; y1: number };
}

// Moore-neighbour walk, clockwise, starting from the top-most left-most set pixel.
const DIRS: [number, number][] = [
  [1, 0],
  [1, 1],
  [0, 1],
  [-1, 1],
  [-1, 0],
  [-1, -1],
  [0, -1],
  [1, -1],
];

export function maskOutline(
  mask: Uint8Array,
  w: number,
  h: number,
): [number, number][] {
  const at = (x: number, y: number) =>
    x >= 0 && y >= 0 && x < w && y < h && mask[y * w + x] === 1;
  let sx = -1;
  let sy = -1;
  outer: for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++)
      if (at(x, y)) {
        sx = x;
        sy = y;
        break outer;
      }
  if (sx < 0) return [];
  const out: [number, number][] = [[sx, sy]];
  let x = sx;
  let y = sy;
  let back = 4;
  for (let guard = 0; guard < w * h * 4; guard++) {
    let found = false;
    for (let k = 0; k < 8; k++) {
      const d = (back + 1 + k) % 8;
      const nx = x + DIRS[d][0];
      const ny = y + DIRS[d][1];
      if (at(nx, ny)) {
        x = nx;
        y = ny;
        back = (d + 4) % 8;
        found = true;
        break;
      }
    }
    if (!found) break;
    if (x === sx && y === sy) break;
    out.push([x, y]);
  }
  return out;
}

/** Largest connected blob of the mask, the person; the rest (a floor shadow's edge, specks) is dropped. */
function largestBlob(mask: Uint8Array, w: number, h: number): Uint8Array {
  const label = new Int32Array(w * h);
  let best = 0;
  let bestSize = 0;
  let next = 0;
  const stack: number[] = [];
  for (let i = 0; i < w * h; i++) {
    if (mask[i] !== 1 || label[i]) continue;
    next++;
    let size = 0;
    stack.push(i);
    label[i] = next;
    while (stack.length) {
      const p = stack.pop() as number;
      size++;
      const px = p % w;
      const py = (p - px) / w;
      for (const [dx, dy] of DIRS) {
        const nx = px + dx;
        const ny = py + dy;
        if (nx < 0 || ny < 0 || nx >= w || ny >= h) continue;
        const q = ny * w + nx;
        if (mask[q] === 1 && !label[q]) {
          label[q] = next;
          stack.push(q);
        }
      }
    }
    if (size > bestSize) {
      bestSize = size;
      best = next;
    }
  }
  const out = new Uint8Array(w * h);
  for (let i = 0; i < w * h; i++) out[i] = label[i] === best ? 1 : 0;
  return out;
}

function loadImage(url: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const image = new Image();
    image.onload = () => resolve(image);
    image.onerror = () => reject(new Error(`Photo failed: ${url}`));
    image.src = url;
  });
}

export async function photoOutline(
  url: string,
  step = 3,
  points = 260,
): Promise<{ outline: Outline; image: HTMLImageElement }> {
  const image = await loadImage(url);
  const w = Math.round(image.naturalWidth / step);
  const h = Math.round(image.naturalHeight / step);
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const ctx = canvas.getContext("2d", { willReadFrequently: true });
  if (!ctx) throw new Error("No 2D canvas for the photo outline.");
  ctx.drawImage(image, 0, 0, w, h);
  const data = ctx.getImageData(0, 0, w, h).data;
  const lum = (i: number) =>
    0.299 * data[i * 4] + 0.587 * data[i * 4 + 1] + 0.114 * data[i * 4 + 2];
  // Backdrop level from the top corners.
  let bg = 0;
  let n = 0;
  for (let y = 0; y < 8; y++)
    for (let x = 0; x < 8; x++) {
      bg += lum(y * w + x) + lum(y * w + (w - 1 - x));
      n += 2;
    }
  bg /= n;
  let mask: Uint8Array = new Uint8Array(w * h);
  for (let i = 0; i < w * h; i++) {
    const r = data[i * 4];
    const g = data[i * 4 + 1];
    const b = data[i * 4 + 2];
    const chroma = Math.max(r, g, b) - Math.min(r, g, b);
    mask[i] = bg - lum(i) > 38 || chroma > 26 ? 1 : 0;
  }
  mask = largestBlob(mask, w, h);
  let x0 = w;
  let y0 = h;
  let x1 = 0;
  let y1 = 0;
  for (let y = 0; y < h; y++)
    for (let x = 0; x < w; x++)
      if (mask[y * w + x]) {
        x0 = Math.min(x0, x);
        x1 = Math.max(x1, x);
        y0 = Math.min(y0, y);
        y1 = Math.max(y1, y);
      }
  const walk = maskOutline(mask, w, h);
  const stepN = Math.max(1, Math.floor(walk.length / points));
  const loop: [number, number][] = [];
  for (let i = 0; i < walk.length; i += stepN)
    loop.push([(walk[i][0] + 0.5) / w, (walk[i][1] + 0.5) / h]);
  if (loop.length) loop.push(loop[0]);
  return {
    image,
    outline: {
      points: loop,
      box: { x0: x0 / w, y0: y0 / h, x1: (x1 + 1) / w, y1: (y1 + 1) / h },
    },
  };
}
