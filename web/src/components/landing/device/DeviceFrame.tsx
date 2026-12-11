import type { CSSProperties, PointerEventHandler, ReactNode } from "react";
import clsx from "clsx";
import type { DeviceKind } from "../landing-clips";

// The device of the landing (spec C85 §1.7): a front-on frame in one dark
// finish in both themes, the screen under it. The frame box is Figma file A's
// Phone Mockup, 411 by 869, with the screen at 9, 8 and 393 by 852; the
// bezel drawing is replaced by file A's exported bezel (lane F) without
// moving the screen. Nothing is ever drawn over a screen but the bezel; at
// rest nothing moves, and a device is never a control.
export const FRAME = { width: 411, height: 869 } as const;
export const SCREEN = {
  x: 9,
  y: 8,
  width: 393,
  height: 852,
  radius: 55,
} as const;

/** Where the screen sits in the frame box, in percent, so it scales with any frame width. */
export const SCREEN_STYLE: CSSProperties = {
  left: `${(SCREEN.x / FRAME.width) * 100}%`,
  top: `${(SCREEN.y / FRAME.height) * 100}%`,
  width: `${(SCREEN.width / FRAME.width) * 100}%`,
  height: `${(SCREEN.height / FRAME.height) * 100}%`,
  borderRadius: `${(SCREEN.radius / SCREEN.width) * 100}% / ${(SCREEN.radius / SCREEN.height) * 100}%`,
};

const OUTER_RADIUS: Record<DeviceKind, number> = { iphone: 64, android: 46 };
const SCREEN_RADIUS: Record<DeviceKind, number> = { iphone: 55, android: 38 };

/**
 * Device sizes (§1.7): "single" (How It Works, Trust) 340, 300 and 260 wide
 * at 1440, 834 and 393; "pair", a device in a row with others (For
 * Designers, Get the App), 300, 280 and 260. No device is ever narrower than
 * 260, so in-screen 15 pt text never renders under 9 px.
 */
export type DeviceSize = "single" | "pair" | "fluid";

/** "fluid" fills the width its row gives it (the phone strips of every section). */
export const DEVICE_SIZES: Record<DeviceSize, string> = {
  fluid: "(min-width: 1180px) 244px, (min-width: 744px) 200px, 112px",
  single: "(min-width: 1180px) 340px, (min-width: 744px) 300px, 260px",
  pair: "(min-width: 1180px) 300px, (min-width: 744px) 280px, 260px",
};

function roundedRect(
  x: number,
  y: number,
  w: number,
  h: number,
  r: number,
): string {
  return `M${x + r} ${y}H${x + w - r}A${r} ${r} 0 0 1 ${x + w} ${y + r}V${y + h - r}A${r} ${r} 0 0 1 ${x + w - r} ${y + h}H${x + r}A${r} ${r} 0 0 1 ${x} ${y + h - r}V${y + r}A${r} ${r} 0 0 1 ${x + r} ${y}Z`;
}

/** The bezel: the band, the black border round the screen, and the island or punch-hole camera. */
function Bezel({ kind }: { kind: DeviceKind }) {
  const outer = OUTER_RADIUS[kind];
  const screen = roundedRect(
    SCREEN.x,
    SCREEN.y,
    SCREEN.width,
    SCREEN.height,
    SCREEN_RADIUS[kind],
  );
  return (
    <svg
      viewBox={`0 0 ${FRAME.width} ${FRAME.height}`}
      aria-hidden="true"
      data-bezel={kind}
      className="pointer-events-none absolute inset-0 size-full"
    >
      <path
        fillRule="evenodd"
        fill="#2b2c31"
        d={`${roundedRect(0, 0, FRAME.width, FRAME.height, outer)}${screen}`}
      />
      <path
        fillRule="evenodd"
        fill="#0b0b0d"
        d={`${roundedRect(2.5, 2.5, FRAME.width - 5, FRAME.height - 5, outer - 2.5)}${screen}`}
      />
      {kind === "iphone" ? (
        <rect x={145.5} y={19} width={120} height={35} rx={17.5} fill="#000" />
      ) : (
        <circle cx={205.5} cy={26} r={6} fill="#000" />
      )}
    </svg>
  );
}

export function DeviceFrame({
  kind,
  size,
  children,
  control,
  holdControl = control != null,
  className,
  onPointerUp,
}: {
  kind: DeviceKind;
  size: DeviceSize;
  /** The screen: a recording, a still or a picture, filling the screen rectangle. */
  children: ReactNode;
  /** The control under the device: its 44 px circle, right-aligned, 12 px below. */
  control?: ReactNode;
  /** Hold the 56 px control row: a device with a recording holds it (a clip's stage is fixed in the build, so nothing shifts); a still or picture never offers a control and holds no empty row under it. One frame showing several screens holds it for all. */
  holdControl?: boolean;
  className?: string;
  /** A touch or pen release on the device (a tap shows its control). */
  onPointerUp?: PointerEventHandler<HTMLDivElement>;
}) {
  return (
    <div
      data-device=""
      data-device-kind={kind}
      data-device-size={size}
      onPointerUp={onPointerUp}
      className={clsx(
        "group/device relative flex flex-col",
        size === "fluid" ? "w-full min-w-0" : "shrink-0",
        className,
      )}
      style={
        size === "fluid" ? undefined : { width: `var(--ln-device-${size})` }
      }
    >
      <div
        data-device-frame=""
        className="relative w-full [box-shadow:var(--ln-device-shadow)]"
        style={{
          aspectRatio: `${FRAME.width} / ${FRAME.height}`,
          borderRadius: `${(OUTER_RADIUS[kind] / FRAME.width) * 100}% / ${(OUTER_RADIUS[kind] / FRAME.height) * 100}%`,
        }}
      >
        <div
          data-device-screen=""
          className="absolute overflow-hidden bg-black"
          style={{
            ...SCREEN_STYLE,
            borderRadius: `${(SCREEN_RADIUS[kind] / SCREEN.width) * 100}% / ${(SCREEN_RADIUS[kind] / SCREEN.height) * 100}%`,
          }}
        >
          {children}
        </div>
        <Bezel kind={kind} />
      </div>
      {holdControl ? (
        <div
          data-device-controls=""
          className="flex h-14 items-end justify-end"
        >
          {control}
        </div>
      ) : null}
    </div>
  );
}
