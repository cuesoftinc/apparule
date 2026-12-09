// The frame of the signed-out pages (sign-in and the sign-in callback),
// designed for each width [7 Dec 2026, C84, C87]: under 744 the phone's
// single column with 16 px edges (C91); from 744 the Welcome Hero
// photograph across the top, as tall as the width allows while the form
// still fits under it, with the form at a readable 400 px below; from 1024
// the photograph fills the left half, edge to edge and the full height,
// with the form centred on both axes in the right half, as wide sign-in
// pages draw it (the owner's reference is Instagram web). The form column
// is the frame's only content column, so every page in the frame shares
// its edges, its vertical rhythm and its centring.
// The photograph covers its box and is framed on the model's head at every
// box shape: the head is centred where the box crops, and never cut.
// The age step, the parent hold and the parent's approval page use it too.
// Lock: e2e/auth-frame.spec.ts.
import type { CSSProperties, ReactNode } from "react";
import Image from "next/image";
import clsx from "clsx";
import { Check } from "lucide-react";

/** The Figma Welcome Hero photograph and its Fits You pill. */
const HERO = {
  src: "/demo/welcome-hero.jpg",
  alt: "A smiling woman in a strapless Ankara dress",
  pill: "Fits You · Bust 36.5 in · Shoulder 15.0 in",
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
  wide = false,
  testId,
  className,
}: {
  children: ReactNode;
  /** A 512 px form column (the parent's approval card), not the 400 px one. */
  wide?: boolean;
  testId?: string;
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
      data-testid={testId}
      className="flex min-h-dvh flex-1 flex-col lg:grid lg:grid-cols-2"
    >
      <figure
        data-auth-hero=""
        className="relative hidden h-[max(52vw,min(79vw,calc(100dvh-480px)))] shrink-0 overflow-hidden bg-raised [container-type:size] md:block lg:sticky lg:top-0 lg:h-dvh"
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
        <figcaption className="absolute bottom-6 left-6 flex h-8 items-center gap-1.5 rounded-pill bg-media-pill px-3 text-micro font-semibold text-on-media lg:bottom-8 lg:left-8">
          <Check size={14} strokeWidth={2.5} aria-hidden />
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
        <div
          data-auth-column=""
          className={clsx(
            "flex w-full flex-col",
            wide ? "max-w-[512px]" : "max-w-[400px]",
          )}
        >
          {children}
        </div>
      </div>
    </main>
  );
}
