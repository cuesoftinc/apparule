// Bakes a CMU motion-capture runway walk onto the landing body's skeleton.
// Usage: node scripts/bake-mocap-walk.mjs <subject.asf> <motion.amc> <out.json>
// Writes one seamless walk cycle (in place), the stop that follows it, and the speed to advance the root at.
import { writeFileSync } from "node:fs";
import { Matrix4, Object3D, Quaternion, Vector3 } from "three";
import { parseAmc, parseAsf, pose } from "./lib/acclaim.mjs";

const [asfPath, amcPath, outPath] = process.argv.slice(2);
if (!asfPath || !amcPath || !outPath)
  throw new Error("usage: bake-mocap-walk.mjs asf amc out.json");

const FPS_IN = 120;
const STEP = 2;
const FPS = FPS_IN / STEP;
const LOOP_END_SEARCH = [3.4, 6.6];
const GROUND_BIAS = { L: 0, R: 0 };
const ARM_OUT = 0.16;
const PERIOD_RANGE = [110, 180];
const HEADING_WINDOW = 0.7;
const REF_FRAME = 60;

// Rig constants (mirror web/src/components/landing/scenes/body.ts).
const HIP_Y = 0.87;
const KNEE_Y = 0.47;
const ANKLE_Y = 0.075;
const HIP_X = 0.085;
const SHOULDER = new Vector3(0.19, 1.33, 0.02);
const ELBOW = new Vector3(0.4, 1.12, 0.04);
const WRIST = new Vector3(0.525, 0.88, 0.26);
const THIGH = HIP_Y - KNEE_Y;
const SHIN = KNEE_Y - ANKLE_Y;

const Y = new Vector3(0, 1, 0);
const skel = parseAsf(asfPath);
const frames = parseAmc(amcPath);
const poses = frames.map((f) => pose(skel, f));
const v3 = (a) => new Vector3(a[0], a[1], a[2]);
const center = (p) =>
  v3(p.joints.lfemur).add(v3(p.joints.rfemur)).multiplyScalar(0.5);
const refPose = poses[60];
const MOCAP_ANKLE_Y = refPose.joints.lfoot[1];
const boneLength = (a, b) =>
  v3(refPose.joints[a]).distanceTo(v3(refPose.joints[b]));
// Scaled so a straight capture leg is as long as the rig's.
const SCALE =
  (HIP_Y - ANKLE_Y) /
  (boneLength("lfemur", "ltibia") + boneLength("ltibia", "lfoot"));
console.log(`leg scale ${SCALE.toFixed(3)}`);
const rotY = (a) => new Quaternion().setFromAxisAngle(Y, a);

const yawOf = (p) => {
  const left = v3(p.joints.lfemur).sub(v3(p.joints.rfemur));
  left.y = 0;
  const fwd = new Vector3().crossVectors(left, Y);
  return Math.atan2(fwd.x, fwd.z);
};
const rootQuat = (p) => {
  const m = p.rot.root;
  return new Quaternion().setFromRotationMatrix(
    new Matrix4().set(
      m[0],
      m[1],
      m[2],
      0,
      m[3],
      m[4],
      m[5],
      0,
      m[6],
      m[7],
      m[8],
      0,
      0,
      0,
      0,
      1,
    ),
  );
};
const swing = (a, b) =>
  new Quaternion().setFromUnitVectors(
    a.clone().normalize(),
    b.clone().normalize(),
  );

// Path heading: the pelvis yaw unwrapped and averaged over a stride, so the walk can be straightened.
const rawYaw = [];
poses.forEach((p, f) => {
  let a = yawOf(p);
  if (f) {
    while (a - rawYaw[f - 1] > Math.PI) a -= 2 * Math.PI;
    while (a - rawYaw[f - 1] < -Math.PI) a += 2 * Math.PI;
  }
  rawYaw.push(a);
});
const win = Math.round(HEADING_WINDOW * FPS_IN);
const headingAt = rawYaw.map((_, f) => {
  let sum = 0;
  let n = 0;
  for (
    let k = Math.max(0, f - win);
    k <= Math.min(rawYaw.length - 1, f + win);
    k++
  ) {
    sum += rawYaw[k];
    n++;
  }
  return sum / n;
});

// Joint start positions per rig bone: [from, to] in the CMU skeleton.
const SEGMENTS = {
  thighL: ["lfemur", "ltibia"],
  shinL: ["ltibia", "lfoot"],
  footL: ["lfoot", "ltoes"],
  thighR: ["rfemur", "rtibia"],
  shinR: ["rtibia", "rfoot"],
  footR: ["rfoot", "rtoes"],
  armL: ["lhumerus", "lradius"],
  forearmL: ["lradius", "lwrist"],
  armR: ["rhumerus", "rradius"],
  forearmR: ["rradius", "rwrist"],
};
const PARENT = {
  thighL: "hips",
  shinL: "thighL",
  footL: "shinL",
  thighR: "hips",
  shinR: "thighR",
  footR: "shinR",
  armL: "hips",
  forearmL: "armL",
  armR: "hips",
  forearmR: "armR",
};
const ORDER = ["hips", ...Object.keys(SEGMENTS)];
const upperAxis = ELBOW.clone().sub(SHOULDER).normalize();
const foreAxis = WRIST.clone().sub(ELBOW).normalize();
const mirrorX = (v) => new Vector3(-v.x, v.y, v.z);
const REST_DIR = {
  thighL: new Vector3(0, -1, 0),
  shinL: new Vector3(0, -1, 0),
  footL: new Vector3(0, -0.3, 0.95),
  thighR: new Vector3(0, -1, 0),
  shinR: new Vector3(0, -1, 0),
  footR: new Vector3(0, -0.3, 0.95),
  armL: upperAxis.clone(),
  forearmL: foreAxis.clone(),
  armR: mirrorX(upperAxis),
  forearmR: mirrorX(foreAxis),
};

const ref = poses[REF_FRAME];
const yawRef = yawOf(ref);
const refRoot = rootQuat(ref);
const dirOf = (p, name, heading) => {
  const [a, b] = SEGMENTS[name];
  return v3(p.joints[b])
    .sub(v3(p.joints[a]))
    .applyAxisAngle(Y, -heading)
    .normalize();
};
const refDir = Object.fromEntries(
  ORDER.slice(1).map((n) => [n, dirOf(ref, n, yawRef)]),
);

/** Two-bone IK in the rig's own bone lengths: the ankle lands where the capture put it, the knee on the capture's side. */
function solveLeg(hip, ankle, kneeSide) {
  const d = Math.min(
    THIGH + SHIN - 0.002,
    Math.max(Math.abs(THIGH - SHIN) + 0.01, ankle.length()),
  );
  const u = ankle.clone().normalize();
  const a = (d * d + THIGH * THIGH - SHIN * SHIN) / (2 * d);
  const h = Math.sqrt(Math.max(0, THIGH * THIGH - a * a));
  const n = kneeSide
    .clone()
    .sub(u.clone().multiplyScalar(kneeSide.dot(u)))
    .normalize();
  const knee = u.clone().multiplyScalar(a).add(n.multiplyScalar(h));
  void hip;
  return {
    thigh: knee.clone().normalize(),
    shin: u.clone().multiplyScalar(d).sub(knee).normalize(),
  };
}

/** Local quaternion of every rig bone for one mocap frame, with the walker facing `heading`. */
function retarget(p, heading) {
  const world = {};
  const local = {};
  const delta = rootQuat(p).multiply(refRoot.clone().invert());
  world.hips = rotY(-heading).multiply(delta).multiply(rotY(yawRef));
  local.hips = world.hips.clone();
  const c = center(p);
  const rel = (name) =>
    v3(p.joints[name]).sub(c).applyAxisAngle(Y, -heading).multiplyScalar(SCALE);
  const legs = {};
  for (const [side, sign] of [
    ["L", 1],
    ["R", -1],
  ]) {
    const prefix = side === "L" ? "l" : "r";
    const hipOurs = new Vector3(sign * HIP_X, 0, 0).applyQuaternion(world.hips);
    const ankle = rel(`${prefix}foot`).sub(hipOurs);
    ankle.y -= GROUND_BIAS[side];
    const kneeSide = rel(`${prefix}tibia`).sub(rel(`${prefix}femur`));
    legs[side] = solveLeg(hipOurs, ankle, kneeSide);
  }
  for (const name of ORDER.slice(1)) {
    const side = name.endsWith("L") ? "L" : "R";
    let target;
    if (name.startsWith("thigh")) target = legs[side].thigh.clone();
    else if (name.startsWith("shin")) target = legs[side].shin.clone();
    else if (name.startsWith("arm") || name.startsWith("forearm")) {
      // Arms hang as captured, held a little off the hips so the cloth clears them.
      const sign = side === "L" ? 1 : -1;
      target = dirOf(p, name, heading)
        .add(new Vector3(sign * ARM_OUT, 0, 0))
        .normalize();
    } else {
      const d = dirOf(p, name, heading);
      target = REST_DIR[name].clone().applyQuaternion(swing(refDir[name], d));
    }
    const parent = world[PARENT[name]];
    const inParent = target.applyQuaternion(parent.clone().invert());
    local[name] = swing(REST_DIR[name], inParent);
    world[name] = parent.clone().multiply(local[name]);
  }
  return local;
}

const hipsHeight = (p) => center(p).y;
// Straightened hips path: every step is turned into the heading of its frame and summed.
const pathOf = (from, to) => {
  const out = new Map([[from, new Vector3()]]);
  const acc = new Vector3();
  for (let f = from + 1; f <= to; f++) {
    const step = center(poses[f]).sub(center(poses[f - 1]));
    step.y = 0;
    acc.add(step.applyAxisAngle(Y, -headingAt[f]));
    out.set(f, acc.clone());
  }
  return out;
};

// Find a seamless cycle: the pair of frames, one stride-pair apart, whose poses and velocities match best.
const rel = (p, heading) =>
  ORDER.slice(1).flatMap((n) => {
    const a = v3(p.joints[SEGMENTS[n][1]])
      .sub(v3(p.joints.root))
      .applyAxisAngle(Y, -heading);
    return [a.x, a.y, a.z];
  });
let best = null;
for (
  let j = Math.round(LOOP_END_SEARCH[0] * FPS_IN);
  j <= LOOP_END_SEARCH[1] * FPS_IN;
  j++
) {
  for (let P = PERIOD_RANGE[0]; P <= PERIOD_RANGE[1]; P += STEP) {
    const i = j - P;
    const ha = headingAt[i];
    const hb = headingAt[j];
    const A = rel(poses[i], ha);
    const B = rel(poses[j], hb);
    const A2 = rel(poses[i + 3], ha);
    const B2 = rel(poses[j + 3], hb);
    let d = 0;
    for (let k = 0; k < A.length; k++) {
      d += (A[k] - B[k]) ** 2 + 4 * (A2[k] - A[k] - (B2[k] - B[k])) ** 2;
    }
    if (!best || d < best.d) best = { d, i, P };
  }
}
if (!best) throw new Error("no loop found");
const c0 = best.i;
const c1 = best.i + best.P;
const T = (c1 - c0) / FPS_IN;
const earliest = Math.max(1, c0 - Math.round(1.2 * FPS_IN));
const path = pathOf(earliest, poses.length - 1);
const origin = path.get(c0).clone();
for (const [f, v] of path) path.set(f, v.clone().sub(origin));
const pathBefore = (f) => path.get(f).clone();
const drift = path.get(c1).clone();
const speed = (drift.z / T) * SCALE;
console.log(
  `cycle ${(c0 / FPS_IN).toFixed(2)}s to ${(c1 / FPS_IN).toFixed(2)}s (${T.toFixed(2)}s), mismatch ${best.d.toFixed(5)}, heading ${((headingAt[c0] * 180) / Math.PI).toFixed(0)} to ${((headingAt[c1] * 180) / Math.PI).toFixed(0)} deg`,
);
console.log(
  `advance ${speed.toFixed(3)} m/s, lateral drift ${drift.x.toFixed(3)} m over the cycle`,
);

const hipPosition = (offset) => [
  +(offset.x * SCALE).toFixed(4),
  +(ANKLE_Y + (offset.yAbs - MOCAP_ANKLE_Y) * SCALE).toFixed(4),
  +(offset.z * SCALE).toFixed(4),
];

const fixQuat = (q, last) => {
  if (last && q.dot(last) < 0) q.set(-q.x, -q.y, -q.z, -q.w);
  return q;
};
// Cycle samples, in place, with the linear drift removed. The last frames cross-fade into the stretch one cycle
// earlier, so the loop closes exactly on its first frame.
const cycleFrames = [];
for (let f = c0; f < c1; f += STEP) cycleFrames.push(f);
const FADE = Math.round(0.45 * FPS_IN);
const cycle = {
  times: [],
  hips: [],
  q: Object.fromEntries(ORDER.map((n) => [n, []])),
};
const cycleSample = (f) => {
  const t = (f - c0) / FPS_IN;
  const h = path
    .get(f)
    .clone()
    .sub(drift.clone().multiplyScalar(t / T));
  return {
    hips: new Vector3(h.x, hipsHeight(poses[f]), h.z),
    local: retarget(poses[f], headingAt[f]),
  };
};
cycleFrames.forEach((f) => {
  const t = (f - c0) / FPS_IN;
  cycle.times.push(+t.toFixed(4));
  const sample = cycleSample(f);
  const into = f - (c1 - FADE);
  // Past the fade start the stretch that ended one cycle before `f` takes over smoothly.
  if (into > 0) {
    const w = into / FADE;
    const earlier = f - (c1 - c0);
    const h = path
      .get(f)
      .clone()
      .sub(drift.clone().multiplyScalar(t / T));
    const he = pathBefore(earlier);
    const eh = he.sub(
      drift.clone().multiplyScalar((earlier - c0) / FPS_IN / T),
    );
    const other = {
      hips: new Vector3(eh.x, hipsHeight(poses[earlier]), eh.z),
      local: retarget(poses[earlier], headingAt[earlier]),
    };
    sample.hips = new Vector3(h.x, hipsHeight(poses[f]), h.z).lerp(
      other.hips,
      w * w * (3 - 2 * w),
    );
    for (const n of ORDER)
      sample.local[n].slerp(
        fixQuat(other.local[n].clone(), sample.local[n]),
        w * w * (3 - 2 * w),
      );
  }
  cycle.hips.push(
    ...hipPosition({ x: sample.hips.x, z: sample.hips.z, yAbs: sample.hips.y }),
  );
  for (const n of ORDER) {
    const prev = cycle.q[n].length
      ? new Quaternion(...cycle.q[n].slice(-4))
      : null;
    const q = fixQuat(sample.local[n].clone(), prev);
    cycle.q[n].push(q.x, q.y, q.z, q.w);
  }
});
cycle.times.push(+T.toFixed(4));
cycle.hips.push(cycle.hips[0], cycle.hips[1], cycle.hips[2]);
for (const n of ORDER) cycle.q[n].push(...cycle.q[n].slice(0, 4));

// Check foot contact: ankle travel while the foot is on the floor.
const rig = {};
const make = (name, x, y, z) => {
  const o = new Object3D();
  o.name = name;
  o.position.set(x, y, z);
  rig[name] = o;
  return o;
};
const hipsO = make("hips", 0, HIP_Y, 0);
const wire = (parent, o) => (parent.add(o), o);
wire(hipsO, make("thighL", HIP_X, 0, 0));
wire(rig.thighL, make("shinL", 0, KNEE_Y - HIP_Y, 0));
wire(rig.shinL, make("footL", 0, ANKLE_Y - KNEE_Y, 0));
wire(hipsO, make("thighR", -HIP_X, 0, 0));
wire(rig.thighR, make("shinR", 0, KNEE_Y - HIP_Y, 0));
wire(rig.shinR, make("footR", 0, ANKLE_Y - KNEE_Y, 0));
const ankleAt = (name, hips, quats, root) => {
  rig.hips.position.set(hips[0] + root.x, hips[1], hips[2] + root.z);
  for (const n of Object.keys(rig))
    rig[n].quaternion.set(quats[n][0], quats[n][1], quats[n][2], quats[n][3]);
  rig.hips.updateMatrixWorld(true);
  return rig[name].getWorldPosition(new Vector3());
};
for (const side of ["footL", "footR"]) {
  let worst = 0;
  let sum = 0;
  let count = 0;
  let minY = 9;
  let prev = null;
  const n = cycle.times.length - 1;
  for (let k = 0; k <= n * 4; k++) {
    const idx = k % n;
    const t = Math.floor(k / n) * T + cycle.times[idx];
    const quats = Object.fromEntries(
      ORDER.map((b) => [b, cycle.q[b].slice(idx * 4, idx * 4 + 4)]),
    );
    const a = ankleAt(
      side,
      cycle.hips.slice(idx * 3, idx * 3 + 3),
      quats,
      new Vector3(0, 0, speed * t),
    );
    minY = Math.min(minY, a.y);
    if (prev && a.y < ANKLE_Y + 0.02 && prev.y < ANKLE_Y + 0.02) {
      const d = Math.hypot(a.x - prev.x, a.z - prev.z) / (STEP / FPS_IN);
      worst = Math.max(worst, d);
      sum += d;
      count++;
    }
    prev = a;
  }
  console.log(
    `${side}: ankle min height ${minY.toFixed(3)}, grounded frames ${count}, mean slide ${(sum / Math.max(1, count)).toFixed(3)} m/s, worst ${worst.toFixed(3)} m/s`,
  );
}

// The stop pose: both feet low and close together, her weight settled between them.
let stopTime = 0;
{
  let bestScore = Infinity;
  const n = cycle.times.length - 1;
  for (let k = 0; k < n; k++) {
    const quats = Object.fromEntries(
      ORDER.map((b) => [b, cycle.q[b].slice(k * 4, k * 4 + 4)]),
    );
    const l = ankleAt(
      "footL",
      cycle.hips.slice(k * 3, k * 3 + 3),
      quats,
      new Vector3(),
    );
    const r = ankleAt(
      "footR",
      cycle.hips.slice(k * 3, k * 3 + 3),
      quats,
      new Vector3(),
    );
    const score =
      4 * (Math.max(l.y, r.y) - ANKLE_Y) +
      Math.abs(l.z - r.z) +
      Math.abs(l.x + r.x) * 0.5;
    if (k % 6 === 0)
      console.log(
        `  key ${k} t=${cycle.times[k]} ankles ${l.y.toFixed(3)} ${r.y.toFixed(3)} apart ${(l.z - r.z).toFixed(3)} score ${score.toFixed(3)}`,
      );
    if (score < bestScore) {
      bestScore = score;
      stopTime = cycle.times[k];
    }
  }
  console.log(
    `stop pose at ${stopTime}s of the cycle, score ${bestScore.toFixed(3)}`,
  );
}
const round = (list) => list.map((n) => +n.toFixed(4));
// The pose she settles into once stopped: the capture's own standing frame.
const standQ = retarget(ref, yawRef);
const stand = {
  hips: hipPosition({ x: 0, z: 0, yAbs: hipsHeight(ref) }),
  q: Object.fromEntries(
    ORDER.map((n) => [
      n,
      [standQ[n].x, standQ[n].y, standQ[n].z, standQ[n].w].map(
        (v) => +v.toFixed(4),
      ),
    ]),
  ),
};

const out = {
  source:
    "CMU Graphics Lab Motion Capture Database, subject 137 (modelling walks), retargeted to the landing body rig",
  fps: FPS,
  speed: +speed.toFixed(4),
  stop: +stopTime.toFixed(4),
  stand,
  bones: ORDER,
  cycle: {
    duration: +T.toFixed(4),
    times: cycle.times,
    hips: round(cycle.hips),
    q: Object.fromEntries(ORDER.map((n) => [n, round(cycle.q[n])])),
  },
};
writeFileSync(outPath, JSON.stringify(out));
console.log(
  `wrote ${outPath}: ${cycle.times.length} keys, ${(JSON.stringify(out).length / 1024).toFixed(0)} KB`,
);
