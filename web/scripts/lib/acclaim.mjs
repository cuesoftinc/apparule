// Reads a CMU Acclaim skeleton (.asf) and motion (.amc) and evaluates forward kinematics.
// Lengths are inches scaled by the ASF unit; they are converted to metres here.
import { readFileSync } from "node:fs";

const toRad = Math.PI / 180;

// 3x3 matrices as flat row-major arrays.
const mul = (a, b) => {
  const o = new Array(9).fill(0);
  for (let r = 0; r < 3; r++)
    for (let c = 0; c < 3; c++)
      for (let k = 0; k < 3; k++) o[r * 3 + c] += a[r * 3 + k] * b[k * 3 + c];
  return o;
};
const transpose = (a) => [a[0], a[3], a[6], a[1], a[4], a[7], a[2], a[5], a[8]];
const apply = (m, v) => [
  m[0] * v[0] + m[1] * v[1] + m[2] * v[2],
  m[3] * v[0] + m[4] * v[1] + m[5] * v[2],
  m[6] * v[0] + m[7] * v[1] + m[8] * v[2],
];
const rx = (a) => {
  const c = Math.cos(a),
    s = Math.sin(a);
  return [1, 0, 0, 0, c, -s, 0, s, c];
};
const ry = (a) => {
  const c = Math.cos(a),
    s = Math.sin(a);
  return [c, 0, s, 0, 1, 0, -s, 0, c];
};
const rz = (a) => {
  const c = Math.cos(a),
    s = Math.sin(a);
  return [c, -s, 0, s, c, 0, 0, 0, 1];
};
const IDENTITY = [1, 0, 0, 0, 1, 0, 0, 0, 1];

/** Rotation for angles (degrees) about x, y, z applied as Rz * Ry * Rx (the Acclaim XYZ convention). */
export function eulerXYZ(x, y, z) {
  return mul(rz(z * toRad), mul(ry(y * toRad), rx(x * toRad)));
}

export function parseAsf(path) {
  const text = readFileSync(path, "utf8").split(/\r?\n/);
  const bones = new Map();
  let scale = 1;
  let section = "";
  let cur = null;
  let hierarchy = false;
  const children = new Map();
  for (const raw of text) {
    const line = raw.trim();
    if (!line || line.startsWith("#")) continue;
    if (line.startsWith(":")) {
      section = line.split(/\s+/)[0];
      continue;
    }
    const p = line.split(/\s+/);
    if (section === ":units" && p[0] === "length") scale = parseFloat(p[1]);
    if (section === ":bonedata") {
      if (p[0] === "begin") cur = { dof: [] };
      else if (p[0] === "end") {
        bones.set(cur.name, cur);
        cur = null;
      } else if (cur) {
        if (p[0] === "name") cur.name = p[1];
        if (p[0] === "direction") cur.direction = p.slice(1).map(Number);
        if (p[0] === "length") cur.length = parseFloat(p[1]);
        if (p[0] === "axis") cur.axis = p.slice(1, 4).map(Number);
        if (p[0] === "dof") cur.dof = p.slice(1);
      }
    }
    if (section === ":hierarchy") {
      if (p[0] === "begin") hierarchy = true;
      else if (p[0] === "end") hierarchy = false;
      else if (hierarchy) children.set(p[0], p.slice(1));
    }
  }
  const metres = (1 / scale) * 0.0254;
  const parent = new Map();
  for (const [name, kids] of children)
    for (const k of kids) parent.set(k, name);
  return { bones, parent, children, metres };
}

export function parseAmc(path) {
  const frames = [];
  let cur = null;
  for (const raw of readFileSync(path, "utf8").split(/\r?\n/)) {
    const line = raw.trim();
    if (!line || line[0] === "#" || line[0] === ":") continue;
    if (/^\d+$/.test(line)) {
      cur = {};
      frames.push(cur);
      continue;
    }
    const p = line.split(/\s+/);
    cur[p[0]] = p.slice(1).map(Number);
  }
  return frames;
}

/**
 * World joint positions (metres) and per-bone pose rotations of one frame.
 * `joints[name]` is the start of the bone; `end[name]` the start of its children.
 */
export function pose(skel, frame) {
  const { bones, children, metres } = skel;
  const joints = {};
  const end = {};
  const rot = {};
  const root = frame.root;
  const rootPos = [root[0] * metres, root[1] * metres, root[2] * metres];
  const rootRot = eulerXYZ(root[3], root[4], root[5]);
  joints.root = rootPos;
  end.root = rootPos;
  rot.root = rootRot;
  const walk = (name) => {
    for (const kid of children.get(name) ?? []) {
      const bone = bones.get(kid);
      const parentRot = rot[name];
      const start = end[name];
      joints[kid] = start;
      const a = bone.axis ?? [0, 0, 0];
      const C = eulerXYZ(a[0], a[1], a[2]);
      const ang = frame[kid] ?? [];
      const v = { rx: 0, ry: 0, rz: 0 };
      bone.dof.forEach((d, i) => (v[d] = ang[i] ?? 0));
      const M = eulerXYZ(v.rx, v.ry, v.rz);
      const local = mul(C, mul(M, transpose(C)));
      const R = mul(parentRot, local);
      rot[kid] = R;
      const seg = apply(
        R,
        bone.direction.map((d) => d * bone.length * metres),
      );
      end[kid] = [start[0] + seg[0], start[1] + seg[1], start[2] + seg[2]];
      walk(kid);
    }
  };
  walk("root");
  return { joints, end, rot };
}

export { IDENTITY, apply, mul, transpose };
