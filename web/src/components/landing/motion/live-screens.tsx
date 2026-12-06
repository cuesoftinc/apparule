"use client";

import type { CSSProperties } from "react";
import type { PhoneScreen as PhoneScreenName } from "../landing-pictures";
import {
  anim,
  Burst,
  Count,
  Cover,
  Crop,
  Patch,
  Ring,
  Ripple,
  Shine,
  Tap,
  Tick,
  type Box,
} from "./live-parts";

// One short story per screen of the app, played over the phone's picture and
// looping while the phone is on screen. Slots are in 0.6 s steps from 0.3 s.
const at = (cx: number, cy: number, d: number): CSSProperties =>
  ({ "--cx": cx, "--cy": cy, "--d": d }) as CSSProperties;
const boxStyle = ([x, y, w, h]: Box): CSSProperties =>
  ({ "--x": x, "--y": y, "--w": w, "--h": h }) as CSSProperties;

function Feed() {
  return (
    <>
      <Crop box={[0, 34.5, 100, 54.5]} name="lp-drift" />
      <Ring cx={35.3} cy={21.9} d={19} />
      <Ring cx={14.8} cy={21.9} d={19} delay={1.3} />
      <Tap cx={50} cy={60} slot={5} />
      <Burst cx={50} cy={60} d={22} slot={6} reach={20} pieces={10} />
    </>
  );
}

const REEL: Box = [2, 10.5, 84.5, 58];
function Reels() {
  return (
    <>
      <Crop box={REEL} name="lp-reel-cur" className="lp-soft" />
      <Cover
        box={REEL}
        screen="feed"
        offset={{ w: 126.6, x: -5.5, y: -63.3 }}
        name="lp-reel-nx"
      />
      <Burst cx={90.5} cy={49.1} d={6.6} slot={6} reach={9} pieces={8} stay />
      <Count
        at="reels.count"
        whole={18}
        tenth={5}
        unit="k"
        from={{ whole: 18, tenth: 4 }}
        slot={7}
        tone="media"
        size={2.9}
      />
      <Crop box={[86.5, 53.7, 8, 4]} name="lp-bn-8" className="lp-fade" />
      <Crop box={[86.5, 67.3, 8, 4]} name="lp-bn-9" className="lp-fade" />
      <Crop box={[86.5, 74.1, 8, 4]} name="lp-bn-10" className="lp-fade" />
      <Crop box={[42, 74.3, 18.2, 3.9]} name="lp-bn-11" className="lp-fade" />
    </>
  );
}

const ROWS = [
  [15, 0, 38.2],
  [36, 5, 43.7],
  [30, 0, 49.2],
  [7, 0, 54.8],
  [29, 0, 60.3],
  [41, 0, 65.8],
] as const;
function Measurements() {
  return (
    <>
      {ROWS.map(([whole, tenth], i) => (
        <Count
          key={i}
          at={`meas.v${i}` as "meas.v0"}
          whole={whole}
          tenth={tenth}
          unit=" in"
          slot={i}
        />
      ))}
      {ROWS.map(([, , y], i) => (
        <Tick key={i} cx={69.4} cy={y} d={4.2} slot={i + 3} />
      ))}
      <Ring cx={12.7} cy={24.2} d={9} tone="fits" />
      <Shine box={[7.1, 88.6, 85.9, 6]} radius={3.2} slot={9} />
    </>
  );
}

const BUTTON: Box = [6.1, 87.5, 87.8, 5.9];
function Request() {
  return (
    <>
      {[0, 1, 2, 3, 4].map((i) => (
        <Patch
          key={i}
          at={`req.r${i}` as "req.r0"}
          className="lp-wipe lp-anim"
          style={anim(["wp", i])}
        >
          <i className="lp-bar" />
          <i className="lp-bar" data-short="" />
        </Patch>
      ))}
      <Tap cx={50} cy={90.4} slot={8} />
      <Ripple box={BUTTON} radius={2.9} slot={8} />
      <Patch
        at="req.btn"
        className="lp-sent lp-anim"
        style={anim(["op", 9], ["pu", 9])}
      >
        <span>Request Sent</span>
      </Patch>
      <Tick cx={33} cy={90.4} d={4.6} slot={10} tone="onAccent" />
    </>
  );
}

const TILES: [number, number][] = [
  [2.2, 44.1],
  [34.3, 44.1],
  [66.4, 44.1],
  [2.2, 64.1],
  [34.3, 64.1],
  [66.4, 64.1],
];
function DesignerProfile() {
  return (
    <>
      <Count
        at="des.n0"
        whole={126}
        integer
        slot={0}
        tone="number"
        size={4.2}
      />
      <Count
        at="des.n1"
        whole={18}
        tenth={6}
        unit="k"
        slot={1}
        tone="number"
        size={4.2}
      />
      <Count
        at="des.n2"
        whole={412}
        integer
        slot={2}
        tone="number"
        size={4.2}
      />
      <Tap cx={28} cy={34.6} slot={6} />
      <Ripple box={[6.1, 32.1, 42.8, 5.1]} radius={3} slot={6} />
      <Patch
        at="des.follow"
        className="lp-following lp-anim"
        style={
          {
            ...anim(["op", 7], ["pu", 7]),
            "--bgl": "var(--ln-accent-tint)",
            "--bgd": "var(--ln-accent-tint)",
          } as CSSProperties
        }
      >
        <span>Following</span>
      </Patch>
      <Tick cx={14.5} cy={34.6} d={4.2} slot={8} tone="accent" />
      {TILES.map(([x, y], i) => (
        <Crop key={i} box={[x, y, 31.6, 19.8]} name={`lp-zm-${7 + i}`} />
      ))}
      <Burst cx={50.1} cy={54} d={9} slot={8} reach={9} pieces={6} />
    </>
  );
}

function Orders() {
  return (
    <>
      <Patch at="ord.chip4" className="lp-anim" style={anim(["op", 4])} />
      <Patch
        at="ord.pillIn"
        className="lp-pill lp-anim"
        style={{ ...anim(["sc", 5]), "--y": 78 } as CSSProperties}
      >
        <i className="lp-dot" />
        In Progress
      </Patch>
      <Tap cx={77} cy={27.9} slot={7} />
      <Patch at="ord.chip0" className="lp-anim" style={anim(["op", 8])} />
      <Patch
        at="ord.pillOk"
        className="lp-pill lp-anim"
        data-ok=""
        style={{ ...anim(["sc", 9]), "--y": 26.5 } as CSSProperties}
      >
        <i className="lp-dot" />
        Delivered
      </Patch>
    </>
  );
}

function Age() {
  return (
    <>
      <Tap cx={12.7} cy={35.3} slot={2} />
      <Patch
        at="age.radio"
        className="lp-radio-off lp-anim"
        style={anim(["op", 3])}
      />
      <span
        className="lp-c lp-radio lp-anim"
        style={{ ...at(12.7, 35.3, 5.8), ...anim(["sc", 3]) }}
      >
        <i />
      </span>
      <Tap cx={12.7} cy={56.8} slot={6} />
      <span
        className="lp-c lp-box lp-anim"
        style={{ ...at(12.7, 56.8, 5.4), ...anim(["sc", 7]) }}
      />
      <Tick cx={12.7} cy={56.8} d={4} slot={7} tone="onAccent" />
      <Tap cx={50} cy={92} slot={10} />
      <Ripple box={[6.1, 89.1, 87.8, 5.9]} radius={2.9} slot={10} />
      <Patch
        at="age.btn"
        className="lp-sent lp-anim"
        style={anim(["op", 11], ["pu", 11])}
      >
        <span>Request Sent</span>
      </Patch>
      <Tick cx={32} cy={92} d={4.6} slot={11} tone="onAccent" />
    </>
  );
}

const ACCOUNT_ROWS: [number, number][] = [
  [21.2, 1],
  [27.6, 4],
  [34.1, 7],
  [46, 10],
];
function Account() {
  return (
    <>
      {ACCOUNT_ROWS.map(([y, slot]) => (
        <div key={y}>
          <div
            className="lp-a lp-hl lp-anim"
            style={{
              ...boxStyle([3, y - 3.2, 94, 6.4]),
              ...anim(["pk", slot]),
            }}
          />
          <Crop box={[88.4, y - 1.9, 5.6, 3.8]} name={`lp-nd-${slot + 1}`} />
          <Tap cx={40} cy={y} slot={slot} />
        </div>
      ))}
    </>
  );
}

function CaptureFront() {
  return (
    <>
      <div className="lp-a lp-brackets" style={boxStyle([9.4, 17.6, 81.2, 53])}>
        <i />
        <i />
        <i />
        <i />
      </div>
      <div className="lp-a lp-scan" style={boxStyle([11, 19, 78, 50])}>
        <i className="lp-anim" />
      </div>
      <svg
        viewBox="0 0 100 100"
        className="lp-c lp-cd"
        style={at(49.9, 89.6, 19.5)}
      >
        <circle cx="50" cy="50" r="46" pathLength={1} className="lp-anim" />
      </svg>
      {(["3", "2", "1"] as const).map((n) => (
        <span
          key={n}
          className="lp-c lp-digit lp-anim"
          style={{ ...at(49.9, 89.6, 19.5), ...anim(`lp-d${n}`) }}
        >
          {n}
        </span>
      ))}
      <div
        className="lp-a lp-flash lp-anim"
        style={{ ...boxStyle([10, 17.8, 80, 52.2]), ...anim(["fl", 12]) }}
      />
      <Crop box={[31.5, 65.2, 37, 3.8]} name="lp-bn-12" className="lp-fade" />
    </>
  );
}

const CHECKS = [52.6, 58.1, 63.6];
function CaptureChecking() {
  return (
    <>
      {CHECKS.map((y, i) => (
        <div key={y}>
          <Patch at={`chk.t${i}` as "chk.t0"} />
          <Tick cx={10} cy={y} d={4.4} slot={1 + i * 2} />
        </div>
      ))}
      <Ring cx={10} cy={69.3} d={7} tone="warn" />
      <Crop box={[53.5, 44.1, 28.3, 2.9]} name="lp-bn-8" className="lp-fade" />
      <Shine box={[7.1, 81.2, 85.9, 6]} radius={3.2} slot={9} />
      <Tap cx={50} cy={84.2} slot={10} />
      <Ripple box={[7.1, 81.2, 85.9, 6]} radius={3.2} slot={10} />
    </>
  );
}

const SCREENS: Record<PhoneScreenName, () => React.ReactNode> = {
  feed: Feed,
  reels: Reels,
  measurements: Measurements,
  "request-review": Request,
  "capture-front": CaptureFront,
  "capture-checking": CaptureChecking,
  "account-and-data": Account,
  "age-and-parent-consent": Age,
  "designer-profile": DesignerProfile,
  orders: Orders,
};

export function LiveScreen({ screen }: { screen: PhoneScreenName }) {
  const Story = SCREENS[screen];
  return Story ? <Story /> : null;
}
