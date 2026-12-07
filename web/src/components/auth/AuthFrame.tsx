// The frame of the signed-out pages (sign-in, the sign-in callback and the
// age step), designed for each width [7 Dec 2026, C84, C87]: under 744 the
// phone's single column with 16 px edges (C91); from 744 the Welcome Hero
// photograph across the top with the form at a readable 400 px below it;
// from 1024 the photograph fills the left half, edge to edge and the full
// height, with the form centred on both axes in the right half, as wide
// sign-in pages draw it (the owner's reference is Instagram web). The form
// column is the frame's only content column, so every page in the frame
// shares its edges, its vertical rhythm and its centring.
// Lock: e2e/auth-frame.spec.ts.
import type { ReactNode } from "react";
import Image from "next/image";
import clsx from "clsx";
import { Check } from "lucide-react";

/** The Figma Welcome Hero photograph and its Fits You pill. */
const HERO = {
  src: "/demo/welcome-hero.jpg",
  alt: "A smiling woman in a strapless Ankara dress",
  pill: "Fits You · Bust 36.5 in · Shoulder 15.0 in",
};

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
        className="relative hidden h-[min(46dvh,560px)] shrink-0 overflow-hidden bg-raised md:block lg:sticky lg:top-0 lg:h-dvh"
      >
        <div className="absolute inset-0">
          <Image
            src={HERO.src}
            alt={HERO.alt}
            fill
            priority
            sizes="(min-width: 1024px) 50vw, 100vw"
            className="object-cover object-[50%_22%]"
          />
        </div>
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
        <div data-auth-column="" className="flex w-full max-w-[400px] flex-col">
          {children}
        </div>
      </div>
    </main>
  );
}
