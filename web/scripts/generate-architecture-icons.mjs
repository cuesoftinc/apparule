// Writes the Apparule architecture illustration set: one isometric soft 3D drawing per kind of component, Light and Dark.
// Usage: node scripts/generate-architecture-icons.mjs [--check]  (writes or checks public/landing/architecture/icons/<kind>[-dark].svg)
// The colours are the landing tokens of src/design/landing-tokens.css and their mixes; no vendor art or logo is used.
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { fileURLToPath } from "node:url";

export const ICON_KINDS = [
  "service",
  "database",
  "cache",
  "stream",
  "bucket",
  "scheduler",
  "mobile",
  "browser",
  "payments",
  "email",
  "push",
];

const mix = (a, b, t) => {
  const pa = a.match(/\w\w/g).map((h) => parseInt(h, 16));
  const pb = b.match(/\w\w/g).map((h) => parseInt(h, 16));
  return `#${pa
    .map((v, i) =>
      Math.round(v + (pb[i] - v) * t)
        .toString(16)
        .padStart(2, "0"),
    )
    .join("")}`;
};

// Top faces are lightest, left faces mid, right faces the deepest tone; light falls from the upper left.
export const PALETTES = {
  light: {
    v1: "#ece9fd",
    v2: "#a296f4",
    v3: "#6d5be8",
    vMid: mix("#a296f4", "#6d5be8", 0.5),
    n1: "#ffffff",
    n2: "#dde2eb",
    n3: "#b9c2d2",
    ink: "#5a6478",
    glow: "#ffffff",
    screen: "#ece9fd",
    shadow: "#1e2433",
    shadowOpacity: 0.14,
  },
  dark: {
    v1: mix("#a296f4", "#ece9fd", 0.55),
    v2: "#a296f4",
    v3: "#6d5be8",
    vMid: mix("#a296f4", "#6d5be8", 0.5),
    n1: "#eef1f6",
    n2: "#aeb8cb",
    n3: "#56627c",
    ink: "#3a4358",
    glow: "#eef1f6",
    screen: "#342f66",
    shadow: "#0e1220",
    shadowOpacity: 0.32,
  },
};

const S = 20;
const O = [48, 64];
const C30 = Math.cos(Math.PI / 6);
const f = (n) => Number(n.toFixed(2));

/** Isometric projection: x runs down to the right, y down to the left, z up. */
const P = (x, y, z) => [
  f(O[0] + (x - y) * C30 * S),
  f(O[1] + (x + y) * 0.5 * S - z * S),
];
const pts = (list) => list.map((p) => P(...p).join(",")).join(" ");
const poly = (list, fill, extra = "") =>
  `<polygon points="${pts(list)}" fill="${fill}"${extra}/>`;

/** Maps 2D art (u, v) onto a plane of the isometric world: the top (z = at), the left face (y = at) or the right (x = at). */
function planeMap(kind, at) {
  return (u, v) =>
    kind === "top" ? P(u, v, at) : kind === "left" ? P(u, at, v) : P(at, u, v);
}

const K = 0.5523;
const num = (attrs, name, fallback = 0) => {
  const m = attrs.match(new RegExp(`\\b${name}="([^"]+)"`));
  return m ? Number(m[1]) : fallback;
};
const str = (attrs, name) =>
  attrs.match(new RegExp(`\\b${name}="([^"]+)"`))?.[1];
const paint = (attrs) =>
  [
    "fill",
    "stroke",
    "stroke-width",
    "stroke-linecap",
    "stroke-linejoin",
    "opacity",
  ]
    .map((name) => (str(attrs, name) ? ` ${name}="${str(attrs, name)}"` : ""))
    .join("");

/**
 * Draws 2D art onto a plane with every point transformed, so the file has no matrix transforms or scaling strokes
 * (Figma's SVG import and every browser read it the same). Understands rect, circle, line, polyline and polygon.
 */
function inPlane(kind, at, art) {
  const map = planeMap(kind, at);
  const pt = (u, v) => map(u, v).join(",");
  const out = [];
  for (const [, tag, attrs] of art.matchAll(
    /<(rect|circle|line|polyline|polygon)\b([^>]*)\/>/g,
  )) {
    if (tag === "rect") {
      const x = num(attrs, "x");
      const y = num(attrs, "y");
      const w = num(attrs, "width");
      const h = num(attrs, "height");
      const r = Math.min(num(attrs, "rx"), w / 2, h / 2);
      const k = r * (1 - K);
      out.push(
        `<path d="M${pt(x + r, y)} L${pt(x + w - r, y)} C${pt(x + w - k, y)} ${pt(x + w, y + k)} ${pt(x + w, y + r)} L${pt(x + w, y + h - r)} C${pt(x + w, y + h - k)} ${pt(x + w - k, y + h)} ${pt(x + w - r, y + h)} L${pt(x + r, y + h)} C${pt(x + k, y + h)} ${pt(x, y + h - k)} ${pt(x, y + h - r)} L${pt(x, y + r)} C${pt(x, y + k)} ${pt(x + k, y)} ${pt(x + r, y)} Z"${paint(attrs)}/>`,
      );
    } else if (tag === "circle") {
      const cx = num(attrs, "cx");
      const cy = num(attrs, "cy");
      const r = num(attrs, "r");
      const c = r * K;
      out.push(
        `<path d="M${pt(cx + r, cy)} C${pt(cx + r, cy + c)} ${pt(cx + c, cy + r)} ${pt(cx, cy + r)} C${pt(cx - c, cy + r)} ${pt(cx - r, cy + c)} ${pt(cx - r, cy)} C${pt(cx - r, cy - c)} ${pt(cx - c, cy - r)} ${pt(cx, cy - r)} C${pt(cx + c, cy - r)} ${pt(cx + r, cy - c)} ${pt(cx + r, cy)} Z"${paint(attrs)}/>`,
      );
    } else if (tag === "line") {
      out.push(
        `<path d="M${pt(num(attrs, "x1"), num(attrs, "y1"))} L${pt(num(attrs, "x2"), num(attrs, "y2"))}"${paint(attrs)} fill="none"/>`,
      );
    } else {
      const points = str(attrs, "points")
        .trim()
        .split(/\s+/)
        .map((pair) => pt(...pair.split(",").map(Number)));
      const close = tag === "polygon" ? " Z" : "";
      out.push(`<path d="M${points.join(" L")}${close}"${paint(attrs)}/>`);
    }
  }
  return out.join("");
}

function box([x0, y0, z0], [w, d, h], c) {
  const [x1, y1, z1] = [x0 + w, y0 + d, z0 + h];
  return [
    poly(
      [
        [x0, y1, z0],
        [x1, y1, z0],
        [x1, y1, z1],
        [x0, y1, z1],
      ],
      c.left,
    ),
    poly(
      [
        [x1, y1, z0],
        [x1, y0, z0],
        [x1, y0, z1],
        [x1, y1, z1],
      ],
      c.right,
    ),
    poly(
      [
        [x0, y0, z1],
        [x1, y0, z1],
        [x1, y1, z1],
        [x0, y1, z1],
      ],
      c.top,
    ),
  ].join("");
}

const RX = Math.SQRT2 * C30 * S;
const RY = Math.SQRT2 * 0.5 * S;

function ellipse(cx, cy, z, r, fill, extra = "") {
  const [x, y] = P(cx, cy, z);
  return `<ellipse cx="${x}" cy="${y}" rx="${f(r * RX)}" ry="${f(r * RY)}" fill="${fill}"${extra}/>`;
}

/** The visible side of an upright cylinder (or a cone when the radii differ), from z0 to z1. */
function side(cx, cy, z0, z1, r0, r1, fill) {
  const [bx, by] = P(cx, cy, z0);
  const [tx, ty] = P(cx, cy, z1);
  return `<path d="M${f(tx - r1 * RX)},${ty} L${f(bx - r0 * RX)},${by} A${f(r0 * RX)},${f(r0 * RY)} 0 0 0 ${f(bx + r0 * RX)},${by} L${f(tx + r1 * RX)},${ty} A${f(r1 * RX)},${f(r1 * RY)} 0 0 1 ${f(tx - r1 * RX)},${ty} Z" fill="${fill}"/>`;
}

/** The lower front half of a ring around an upright cylinder, as a line. */
function band(cx, cy, z, r, stroke, width) {
  const [x, y] = P(cx, cy, z);
  return `<path d="M${f(x - r * RX)},${y} A${f(r * RX)},${f(r * RY)} 0 0 0 ${f(x + r * RX)},${y}" fill="none" stroke="${stroke}" stroke-width="${width}" stroke-linecap="round"/>`;
}

const sideGradient = (id, c) =>
  `<linearGradient id="${id}" x1="0" y1="0" x2="1" y2="0"><stop offset="0" stop-color="${c.v2}"/><stop offset="1" stop-color="${c.v3}"/></linearGradient>`;

/** A soft contact shadow on the ground under a footprint of radius r. */
function shadow(c, r = 1.2, cx = 0, cy = 0) {
  const [x, y] = P(cx, cy, 0);
  return `<radialGradient id="s" cx="0.5" cy="0.5" r="0.5"><stop offset="0" stop-color="${c.shadow}" stop-opacity="${c.shadowOpacity}"/><stop offset="0.7" stop-color="${c.shadow}" stop-opacity="${f(c.shadowOpacity * 0.6)}"/><stop offset="1" stop-color="${c.shadow}" stop-opacity="0"/></radialGradient><ellipse cx="${x}" cy="${f(y + 1)}" rx="${f(r * RX)}" ry="${f(r * RY)}" fill="url(#s)"/>`;
}

const violet = (c) => ({ top: c.v1, left: c.v2, right: c.v3 });
const neutral = (c) => ({ top: c.n1, left: c.n2, right: c.n3 });

/** Repeats a drawing a few times along a direction, which gives flat art a solid edge. */
function extrude(svg, dx, dy, steps = 6) {
  let out = "";
  for (let i = steps; i >= 1; i--)
    out += `<g transform="translate(${f((dx * i) / steps)} ${f((dy * i) / steps)})">${svg}</g>`;
  return out;
}

const DRAW = {
  // A shipping container: the long face corrugated, the short end with its doors.
  service(c) {
    const x0 = -1.15;
    const y0 = -0.62;
    const w = 2.3;
    const d = 1.24;
    const h = 1.25;
    let ribs = "";
    for (let i = 1; i < 8; i++) {
      const x = x0 + (w * i) / 8;
      ribs += `<line x1="${P(x, y0 + d, 0.12)[0]}" y1="${P(x, y0 + d, 0.12)[1]}" x2="${P(x, y0 + d, h - 0.12)[0]}" y2="${P(x, y0 + d, h - 0.12)[1]}" stroke="${c.vMid}" stroke-width="1.6" stroke-linecap="round"/>`;
    }
    const xe = x0 + w;
    const door = (y) =>
      `<line x1="${P(xe, y, 0.12)[0]}" y1="${P(xe, y, 0.12)[1]}" x2="${P(xe, y, h - 0.12)[0]}" y2="${P(xe, y, h - 0.12)[1]}" stroke="${c.v2}" stroke-width="1.6" stroke-linecap="round"/>`;
    const handle = (y) =>
      `<line x1="${P(xe, y, 0.45)[0]}" y1="${P(xe, y, 0.45)[1]}" x2="${P(xe, y, 0.8)[0]}" y2="${P(xe, y, 0.8)[1]}" stroke="${c.v1}" stroke-width="2.2" stroke-linecap="round"/>`;
    const rim = `<polygon points="${pts([
      [x0 + 0.1, y0 + 0.1, h],
      [xe - 0.1, y0 + 0.1, h],
      [xe - 0.1, y0 + d - 0.1, h],
      [x0 + 0.1, y0 + d - 0.1, h],
    ])}" fill="none" stroke="${c.v2}" stroke-width="1.2" stroke-linejoin="round"/>`;
    return (
      shadow(c, 1.55) +
      box([x0, y0, 0], [w, d, h], violet(c)) +
      ribs +
      door(y0 + d * 0.5) +
      door(y0 + d * 0.12) +
      door(y0 + d * 0.88) +
      handle(y0 + d * 0.38) +
      handle(y0 + d * 0.62) +
      rim
    );
  },

  // The database cylinder: three stacked discs.
  database(c) {
    const r = 0.95;
    const h = 2.05;
    return (
      `<defs>${sideGradient("g", c)}</defs>` +
      shadow(c, 1.3) +
      side(0, 0, 0, h, r, r, "url(#g)") +
      band(0, 0, h * 0.34, r, c.v1, 2.4) +
      band(0, 0, h * 0.67, r, c.v1, 2.4) +
      ellipse(0, 0, h, r, c.v1) +
      ellipse(0, 0, h, r * 0.62, "none", ` stroke="${c.v2}" stroke-width="1.4"`)
    );
  },

  // A low disc with a lightning bolt over it: fast memory.
  cache(c) {
    const r = 1.05;
    const h = 0.62;
    const [bx, by] = P(0, 0, h + 0.3);
    const bolt = `<polygon points="${[
      [bx + 4, by - 40],
      [bx - 9, by - 15],
      [bx - 1, by - 15],
      [bx - 5, by + 2],
      [bx + 10, by - 24],
      [bx + 2, by - 24],
      [bx + 8, by - 40],
    ]
      .map((p) => p.map(f).join(","))
      .join(" ")}" fill="${c.v3}"/>`;
    const boltFace = `<polygon points="${[
      [bx + 4, by - 40],
      [bx - 9, by - 15],
      [bx - 1, by - 15],
      [bx - 5, by + 2],
      [bx + 10, by - 24],
      [bx + 2, by - 24],
      [bx + 8, by - 40],
    ]
      .map((p) => p.map(f).join(","))
      .join(" ")}" fill="${c.v2}"/>`;
    return (
      `<defs>${sideGradient("g", c)}</defs>` +
      shadow(c, 1.4) +
      side(0, 0, 0, h, r, r, "url(#g)") +
      ellipse(0, 0, h, r, c.v1) +
      ellipse(
        0,
        0,
        h,
        r * 0.66,
        "none",
        ` stroke="${c.v2}" stroke-width="1.4"`,
      ) +
      extrude(bolt, 3.2, 1.6) +
      boltFace
    );
  },

  // An event stream: messages in order on a rail, the newest leaving at the front.
  stream(c) {
    const rail = box([-1.45, -0.55, 0], [2.9, 1.1, 0.26], neutral(c));
    const cube = (x, o) =>
      `<g opacity="${o}">${box([x, -0.4, 0.26], [0.78, 0.8, 0.8], violet(c))}</g>`;
    const chevron = inPlane(
      "top",
      0.26,
      `<polyline points="1.02,-0.3 1.27,0 1.02,0.3" fill="none" stroke="${c.v3}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/>`,
    );
    return (
      shadow(c, 1.6) +
      rail +
      chevron +
      cube(-1.3, 0.4) +
      cube(-0.4, 0.7) +
      cube(0.5 - 0.02, 1)
    );
  },

  // An open bucket, wider at the rim, with a band around it.
  bucket(c) {
    const r0 = 0.74;
    const r1 = 1.02;
    const h = 1.75;
    return (
      `<defs>${sideGradient("g", c)}</defs>` +
      shadow(c, 1.1) +
      side(0, 0, 0, h, r0, r1, "url(#g)") +
      band(0, 0, h * 0.62, r0 + (r1 - r0) * 0.62, c.v1, 2.4) +
      band(0, 0, h * 0.3, r0 + (r1 - r0) * 0.3, c.v1, 1.6) +
      ellipse(0, 0, h, r1, c.v1) +
      ellipse(0, 0, h - 0.02, r1 * 0.84, c.vMid) +
      ellipse(
        0,
        0,
        h - 0.02,
        r1 * 0.84,
        "none",
        ` stroke="${c.v3}" stroke-width="1"`,
      )
    );
  },

  // An alarm clock: two bells on top, a face with its hands, small feet.
  scheduler(c) {
    const y = 0.3;
    const at = (art) => inPlane("left", y, art);
    const rim = at(
      `<circle cx="0" cy="1.3" r="1.08" fill="${c.v3}"/><circle cx="-0.72" cy="2.18" r="0.36" fill="${c.v3}"/><circle cx="0.72" cy="2.18" r="0.36" fill="${c.v3}"/>`,
    );
    const ticks = [0, 1, 2, 3]
      .map((i) => {
        const a = (i * Math.PI) / 2;
        return `<line x1="${f(Math.sin(a) * 0.6)}" y1="${f(1.3 + Math.cos(a) * 0.6)}" x2="${f(Math.sin(a) * 0.72)}" y2="${f(1.3 + Math.cos(a) * 0.72)}" stroke="${c.v3}" stroke-width="2.2" stroke-linecap="round"/>`;
      })
      .join("");
    const front = at(`
<line x1="-0.6" y1="0.42" x2="-0.82" y2="0.05" stroke="${c.v3}" stroke-width="3" stroke-linecap="round"/>
<line x1="0.6" y1="0.42" x2="0.82" y2="0.05" stroke="${c.v3}" stroke-width="3" stroke-linecap="round"/>
<circle cx="-0.72" cy="2.18" r="0.36" fill="${c.v2}"/><circle cx="0.72" cy="2.18" r="0.36" fill="${c.v2}"/>
<circle cx="0" cy="1.3" r="1.08" fill="${c.v2}"/>
<circle cx="0" cy="1.3" r="0.84" fill="${c.n1}"/>
${ticks}
<polyline points="0,1.82 0,1.3 0.4,1.06" fill="none" stroke="${c.v3}" stroke-width="2.8" stroke-linecap="round" stroke-linejoin="round"/>
<circle cx="0" cy="1.3" r="0.1" fill="${c.v3}"/>`);
    return (
      shadow(c, 1.05, 0, 0.1) +
      extrude(rim, C30 * S * 0.38, -0.5 * S * 0.38, 8) +
      front
    );
  },

  // A phone standing up, screen toward the viewer, an app on it.
  mobile(c) {
    const x0 = -0.78;
    const w = 1.56;
    const y = 0.16;
    const body = box([x0, -0.08, 0], [w, 0.24, 2.7], neutral(c));
    const screen = inPlane(
      "left",
      y,
      `
<rect x="${f(x0 + 0.11)}" y="0.18" width="${f(w - 0.22)}" height="2.36" rx="0.14" fill="${c.screen}"/>
<rect x="${f(x0 + 0.24)}" y="2.06" width="${f(w - 0.48)}" height="0.28" rx="0.1" fill="${c.v2}"/>
<rect x="${f(x0 + 0.24)}" y="1.14" width="0.5" height="0.76" rx="0.1" fill="${c.v3}"/>
<rect x="${f(x0 + 0.82)}" y="1.14" width="0.5" height="0.76" rx="0.1" fill="${c.v2}"/>
<rect x="${f(x0 + 0.24)}" y="0.6" width="${f(w - 0.48)}" height="0.38" rx="0.1" fill="${c.v2}" opacity="0.6"/>
<rect x="${f(-0.22)}" y="0.29" width="0.44" height="0.08" rx="0.04" fill="${c.ink}" opacity="0.5"/>
`,
    );
    return shadow(c, 1.0) + body + screen;
  },

  // A browser window: title bar with three dots, an address bar and a page.
  browser(c) {
    const x0 = -1.3;
    const w = 2.6;
    const y = 0.12;
    const frame = box([x0, -0.04, 0], [w, 0.16, 1.9], neutral(c));
    const third = (w - 0.4) / 3;
    const page = inPlane(
      "left",
      y,
      `
<rect x="${x0}" y="1.5" width="${w}" height="0.4" fill="${c.v2}"/>
${[0, 1, 2].map((i) => `<circle cx="${f(x0 + 0.18 + i * 0.18)}" cy="1.7" r="0.06" fill="${c.n1}"/>`).join("")}
<rect x="${f(x0 + 0.76)}" y="1.62" width="${f(w - 0.96)}" height="0.16" rx="0.08" fill="${c.n1}" opacity="0.85"/>
<rect x="${f(x0 + 0.14)}" y="0.9" width="${f(w - 0.28)}" height="0.48" rx="0.06" fill="${c.screen}"/>
<rect x="${f(x0 + 0.28)}" y="1.12" width="0.9" height="0.11" rx="0.055" fill="${c.v3}"/>
<rect x="${f(x0 + 0.28)}" y="0.98" width="0.56" height="0.08" rx="0.04" fill="${c.v2}"/>
${[0, 1, 2].map((i) => `<rect x="${f(x0 + 0.14 + i * (third + 0.06))}" y="0.16" width="${f(third)}" height="0.6" rx="0.06" fill="${c.v1}"/>`).join("")}
`,
    );
    return shadow(c, 1.45, 0, 0.1) + frame + page;
  },

  // A card lying flat in front of a stack of coins.
  payments(c) {
    let coins = "";
    for (let i = 0; i < 4; i++) {
      const z0 = i * 0.24;
      coins +=
        side(0.55, -0.55, z0, z0 + 0.21, 0.55, 0.55, "url(#g)") +
        ellipse(0.55, -0.55, z0 + 0.21, 0.55, c.v1);
    }
    coins += ellipse(
      0.55,
      -0.55,
      0.93,
      0.34,
      "none",
      ` stroke="${c.v2}" stroke-width="1.4"`,
    );
    const card = box([-1.35, -0.25, 0], [2.0, 1.35, 0.12], {
      top: c.v2,
      left: c.v3,
      right: c.v3,
    });
    const face = inPlane(
      "top",
      0.12,
      `
<rect x="-1.35" y="-0.04" width="2.0" height="0.26" fill="${c.v3}"/>
<rect x="-1.12" y="0.4" width="0.4" height="0.3" rx="0.05" fill="${c.v1}"/>
<rect x="-1.12" y="0.84" width="1.05" height="0.09" rx="0.045" fill="${c.v1}" opacity="0.8"/>
`,
    );
    return (
      `<defs>${sideGradient("g", c)}</defs>` +
      shadow(c, 1.55, -0.1, 0.1) +
      coins +
      card +
      face
    );
  },

  // An envelope standing up, its flap folded down, a stamp in the corner.
  email(c) {
    const x0 = -1.2;
    const w = 2.4;
    const y = 0.14;
    const body = box([x0, -0.06, 0], [w, 0.2, 1.6], neutral(c));
    const face = inPlane(
      "left",
      y,
      `
<polyline points="${x0},0 -0.34,0.78" fill="none" stroke="${c.n3}" stroke-width="1.4" stroke-linecap="round"/>
<polyline points="${f(x0 + w)},0 0.34,0.78" fill="none" stroke="${c.n3}" stroke-width="1.4" stroke-linecap="round"/>
<polygon points="${x0},1.6 ${f(x0 + w)},1.6 0,0.66" fill="${c.v1}"/>
<polyline points="${x0},1.6 0,0.66 ${f(x0 + w)},1.6" fill="none" stroke="${c.v2}" stroke-width="2.2" stroke-linejoin="round"/>
<circle cx="0" cy="0.78" r="0.2" fill="${c.v3}"/>
`,
    );
    return shadow(c, 1.4) + body + face;
  },

  // A bell with a badge: a notification has arrived.
  push(c) {
    const [cx, base] = P(0, 0, 0.34);
    const top = base - 48;
    const bell = `<path d="M${cx - 21},${base} C${cx - 19},${base - 10} ${cx - 17},${base - 19} ${cx - 16},${top + 21} C${cx - 15},${top + 6} ${cx - 7},${top} ${cx},${top} C${cx + 7},${top} ${cx + 15},${top + 6} ${cx + 16},${top + 21} C${cx + 17},${base - 19} ${cx + 19},${base - 10} ${cx + 21},${base} Z" fill="url(#g)"/>`;
    return (
      `<defs>${sideGradient("g", c)}</defs>` +
      shadow(c, 1.05) +
      `<circle cx="${cx}" cy="${f(base + 4.5)}" r="5.4" fill="${c.v3}"/>` +
      bell +
      `<ellipse cx="${cx}" cy="${base}" rx="22" ry="6.4" fill="${c.v1}"/>` +
      `<ellipse cx="${cx}" cy="${base}" rx="15" ry="3.8" fill="${c.v2}"/>` +
      `<circle cx="${cx}" cy="${top - 2}" r="4.2" fill="${c.v2}"/>` +
      `<path d="M${cx - 9},${top + 13} C${cx - 8},${top + 8} ${cx - 5},${top + 5} ${cx - 2},${top + 4}" fill="none" stroke="${c.v1}" stroke-width="2.4" stroke-linecap="round" opacity="0.9"/>` +
      `<circle cx="${cx + 17}" cy="${top + 7}" r="8.5" fill="${c.v3}" stroke="${c.glow}" stroke-width="2.6"/>`
    );
  },
};

/** Scale and offset that centre each drawing in the 96 box at one visual size (from its measured bounds). */
const FIT = {
  service: [1.1061, -5.09, -11.85],
  database: [1.0837, -4.02, -2.36],
  cache: [1.0101, -0.48, 2.34],
  stream: [1.0717, -3.44, -12.78],
  bucket: [1.2125, -10.2, -9.68],
  scheduler: [1.0095, 1.29, 6.38],
  mobile: [1.0291, -1.4, 6.56],
  browser: [1.0824, -2.08, -5.64],
  payments: [1.0916, -0.07, -19.98],
  email: [1.2232, -10.72, -15.73],
  push: [1.041, -1.97, 4.88],
};

export function iconSvg(kind, theme) {
  const c = PALETTES[theme];
  const label = `${kind[0].toUpperCase()}${kind.slice(1)}`;
  const [k, tx, ty] = FIT[kind];
  return `<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 96 96" width="96" height="96" role="img" aria-label="${label}"><g transform="matrix(${k} 0 0 ${k} ${tx} ${ty})">${DRAW[kind](c)}</g></svg>\n`;
}

export function iconFile(kind, theme) {
  return theme === "dark" ? `${kind}-dark.svg` : `${kind}.svg`;
}

export function buildIcons() {
  const files = {};
  for (const kind of ICON_KINDS)
    for (const theme of ["light", "dark"])
      files[iconFile(kind, theme)] = iconSvg(kind, theme);
  return files;
}

const here = dirname(fileURLToPath(import.meta.url));
export const ICON_DIR = resolve(here, "../public/landing/architecture/icons");

if (
  process.argv[1] &&
  resolve(process.argv[1]) === fileURLToPath(import.meta.url)
) {
  const files = buildIcons();
  if (process.argv.includes("--check")) {
    // Exit 3 when a committed file differs from what the generator draws (or one is missing).
    const stale = Object.entries(files).filter(([name, svg]) => {
      const path = resolve(ICON_DIR, name);
      return !existsSync(path) || readFileSync(path, "utf8") !== svg;
    });
    console.log(
      `architecture icons: ${Object.keys(files).length} checked, ${stale.length} stale`,
    );
    for (const [name] of stale) console.log(`stale: ${name}`);
    process.exit(stale.length ? 3 : 0);
  }
  mkdirSync(ICON_DIR, { recursive: true });
  for (const [name, svg] of Object.entries(files))
    writeFileSync(resolve(ICON_DIR, name), svg);
  console.log(
    `architecture icons: ${Object.keys(files).length} files in ${ICON_DIR}`,
  );
}
