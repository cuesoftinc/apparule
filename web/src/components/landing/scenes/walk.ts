// The runway walk: a motion-capture cycle baked onto the body's skeleton by
// scripts/bake-mocap-walk.mjs, played with an AnimationMixer whose time is the
// scroll position, so scrubbing runs the walk both ways.
import {
  AnimationClip,
  AnimationMixer,
  Quaternion,
  QuaternionKeyframeTrack,
  Vector3,
  VectorKeyframeTrack,
} from "three";
import type { Body } from "./body";
import { smooth } from "./scene-math";

export interface WalkData {
  fps: number;
  /** Metres per second the root advances while the cycle plays at its own rate. */
  speed: number;
  /** Time in the cycle of the pose she stops in. */
  stop: number;
  bones: string[];
  /** The standing pose she settles into once stopped. */
  stand: { hips: number[]; q: Record<string, number[]> };
  cycle: {
    duration: number;
    times: number[];
    hips: number[];
    q: Record<string, number[]>;
  };
}

export async function loadWalk(
  url: string,
  signal?: AbortSignal,
): Promise<WalkData> {
  const response = await fetch(url, { signal });
  if (!response.ok) throw new Error(`Walk failed: ${url}`);
  return (await response.json()) as WalkData;
}

export interface Walker {
  data: WalkData;
  /** Poses the skeleton at `gait` seconds of walking; the cycle repeats. */
  pose(gait: number): void;
}

export function createWalker(body: Body, data: WalkData): Walker {
  const { cycle } = data;
  const tracks = [
    new VectorKeyframeTrack("hips.position", cycle.times, cycle.hips),
    ...data.bones.map(
      (name) =>
        new QuaternionKeyframeTrack(
          `${name}.quaternion`,
          cycle.times,
          cycle.q[name],
        ),
    ),
  ];
  const clip = new AnimationClip("runway-walk", cycle.duration, tracks);
  const mixer = new AnimationMixer(body.root);
  mixer.clipAction(clip).play();
  return {
    data,
    pose(gait) {
      const t = ((gait % cycle.duration) + cycle.duration) % cycle.duration;
      mixer.setTime(t);
    },
  };
}

export interface Course {
  /** Total length of the route in metres. */
  length: number;
  /** Position and heading (0 faces +Z, the camera) after walking `s` metres. */
  at(s: number): { x: number; z: number; heading: number };
}

const smoothstep = (a: number, b: number, x: number) =>
  smooth(Math.min(1, Math.max(0, (x - a) / (b - a))));

/**
 * Down the runway toward the camera, a half-circle turn away, a few steps
 * out, a half-circle back, and in to the stop at the end of the runway.
 */
export function createCourse(
  length: number,
  radius: number,
  end: { x: number; z: number },
): Course {
  const first = 3.1;
  const arc = Math.PI * radius;
  const away = 0.9;
  const steps = Math.ceil(length / 0.01) + 1;
  const turn1 = first;
  const turn2 = first + arc + away;
  const straight = turn2 + arc;
  const heading = (s: number) => {
    const bend =
      0.22 *
      Math.sin(Math.PI * smoothstep(straight, length, s)) *
      2 *
      smoothstep(straight, length, s);
    return (
      Math.PI * smoothstep(turn1, turn1 + arc, s) +
      Math.PI * smoothstep(turn2, turn2 + arc, s) +
      bend
    );
  };
  const xs = new Float32Array(steps);
  const zs = new Float32Array(steps);
  for (let i = 1; i < steps; i++) {
    const h = heading((i - 0.5) * 0.01);
    xs[i] = xs[i - 1] + Math.sin(h) * 0.01;
    zs[i] = zs[i - 1] + Math.cos(h) * 0.01;
  }
  const ox = end.x - xs[steps - 1];
  const oz = end.z - zs[steps - 1];
  return {
    length,
    at(s) {
      const f = Math.min(steps - 1, Math.max(0, s / 0.01));
      const i = Math.min(steps - 2, Math.floor(f));
      const k = f - i;
      return {
        x: ox + xs[i] + (xs[i + 1] - xs[i]) * k,
        z: oz + zs[i] + (zs[i + 1] - zs[i]) * k,
        heading: heading(s),
      };
    },
  };
}

export interface Timeline {
  /** Seconds of the whole scene. */
  duration: number;
  /** Gait seconds reached after `t` scene seconds: the walk slows to its stop pose. */
  gait(t: number): number;
  /** Fraction (0 to 1) of the way into the settled hold at the end. */
  hold(t: number): number;
  /** Scene time at which the walk starts to slow. */
  slowAt: number;
  /** Gait seconds at the stop pose. */
  end: number;
}

export function createTimeline(
  data: WalkData,
  wanted: number,
  decel: number,
  hold: number,
): Timeline {
  const { duration } = data.cycle;
  const cycles = Math.max(
    1,
    Math.round((wanted - data.stop + decel / 2) / duration),
  );
  const end = cycles * duration + data.stop;
  const slowAt = end - decel / 2;
  return {
    duration: slowAt + decel + hold,
    slowAt,
    end,
    gait(t) {
      if (t <= slowAt) return t;
      const u = Math.min(1, (t - slowAt) / decel);
      return slowAt + (decel / 2) * (1 - (1 - u) * (1 - u));
    },
    hold(t) {
      return Math.min(
        1,
        Math.max(0, (t - slowAt - decel * 0.45) / (decel * 0.55 + hold * 0.5)),
      );
    },
  };
}

/** Lag of the dress behind the hips, in seconds, from the waist down to the hem. */
export const DRESS_LAGS = [0.13, 0.3] as const;

export function handOnHip(): { upper: Vector3; fore: Vector3; mirror: number } {
  return {
    upper: new Vector3(-0.62, -0.74, -0.25).normalize(),
    fore: new Vector3(0.46, -0.74, 0.46).normalize(),
    mirror: -1,
  };
}

export const identityQuat = () => new Quaternion();
