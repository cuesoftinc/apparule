// The frame of the signed-out pages (sign-in and the sign-in callback),
// designed for each width [7 Dec 2026, C84, C87]: under 744 the phone's
// single column with 16 px edges (C91); from 744 the Welcome Hero
// photograph across the top, 38% of the screen's height (never under 18 rem
// or over 79% of its width), so the form sits well above the fold at a
// readable 400 px below; from 1024
// the photograph fills the left half, edge to edge and the full height,
// with the form centred on both axes in the right half, as wide sign-in
// pages draw it (the owner's reference is Instagram web). The form column
// is the frame's only content column, so every page in the frame shares
// its edges, its vertical rhythm and its centring.
// The photograph covers its box and is framed on the model's head at every
// box shape: the head is centred where the box crops, and never cut.
// Lock: e2e/auth-frame.spec.ts.
import { publicAsset } from "@/lib/public-asset";
import type { CSSProperties, ReactNode } from "react";
import Image from "next/image";
import clsx from "clsx";
import { Check } from "@/components/icons";
import { N_ } from "@/i18n/marker";

/** The Figma Welcome Hero photograph and its Fits You pill. */
const HERO = {
  src: publicAsset("/demo/welcome-hero.jpg"),
  alt: N_("A smiling woman in a strapless Ankara dress"),
  pill: N_("Fits You · Bust 36.5 in · Shoulder 15.0 in"),
  width: 960,
  height: 1446,
  /** The head, bun to chin, in the photograph's own pixels. */
  head: { left: 515, top: 40, right: 830, bottom: 470 },
};

const HEAD_CX = (HERO.head.left + HERO.head.right) / 2 / HERO.width;
const HEAD_CY = (HERO.head.top + HERO.head.bottom) / 2 / HERO.width;
const ASPECT = HERO.height / HERO.width;

// Cover the figure (a size container) and centre the head where the box
// crops, clamped so no edge of the box is left uncovered.
const heroFit = {
  "--w": `max(100cqw, ${(100 / ASPECT).toFixed(3)}cqh)`,
  width: "var(--w)",
  left: `clamp(calc(100cqw - var(--w)), calc(50cqw - ${HEAD_CX.toFixed(4)} * var(--w)), 0px)`,
  top: `clamp(calc(100cqh - ${ASPECT.toFixed(5)} * var(--w)), calc(50cqh - ${HEAD_CY.toFixed(4)} * var(--w)), 0px)`,
} as CSSProperties;

export function AuthFrame({
  children,
  busy = false,
  className,
}: {
  children: ReactNode;
  /** The main region is waiting (restore or a callback in flight). */
  busy?: boolean;
  className?: string;
}) {
  return (
    <main
      id="main"
      tabIndex={-1}
      aria-busy={busy || undefined}
      data-auth-frame=""
      className="flex min-h-dvh flex-1 flex-col lg:grid lg:grid-cols-2"
    >
      <figure
        data-auth-hero=""
        className="relative hidden h-[clamp(18rem,38dvh,79vw)] shrink-0 overflow-hidden bg-raised [container-type:size] md:block lg:sticky lg:top-0 lg:h-dvh"
      >
        <Image
          src={HERO.src}
          alt={HERO.alt}
          width={HERO.width}
          height={HERO.height}
          priority
          sizes="(min-width: 1024px) 50vw, 100vw"
          data-auth-hero-image=""
          style={heroFit}
          className="absolute h-auto max-w-none"
        />
        <figcaption className="absolute bottom-6 start-6 flex h-8 items-center gap-1.5 rounded-pill bg-media-pill px-3 text-micro font-semibold text-on-media lg:bottom-8 lg:start-8">
          <Check size={14} aria-hidden />
          {HERO.pill}
        </figcaption>
      </figure>
      <div
        data-auth-pane=""
        className={clsx(
          "flex flex-1 flex-col items-center justify-center px-4 py-16 md:px-8 md:py-12 lg:min-h-dvh lg:px-12",
          className,
        )}
      >
        <div data-auth-column="" className="flex w-full max-w-[400px] flex-col">
          {children}
        </div>
      </div>
    </main>
  );
}
