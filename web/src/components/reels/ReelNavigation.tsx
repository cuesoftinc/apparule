"use client";

// ReelNavigation — Figma `Reel Navigation` 1080:20977: Previous and Next
// buttons on the right edge (wheel and arrow keys move too).
import clsx from "clsx";
import { ChevronDown, ChevronUp } from "lucide-react";

export interface ReelNavigationProps {
  canPrev: boolean;
  canNext: boolean;
  onPrev: () => void;
  onNext: () => void;
  className?: string;
}

const BUTTON =
  "grid size-11 place-items-center rounded-pill bg-raised text-text transition-[transform,background-color] duration-120 ease-standard hover:bg-hover active:scale-90 active:bg-pressed disabled:opacity-40 motion-reduce:transition-none motion-reduce:active:scale-100";

export function ReelNavigation({
  canPrev,
  canNext,
  onPrev,
  onNext,
  className,
}: ReelNavigationProps) {
  return (
    <nav
      aria-label="Reel navigation"
      className={clsx("flex flex-col gap-3", className)}
    >
      <button
        type="button"
        aria-label="Previous Reel"
        disabled={!canPrev}
        onClick={onPrev}
        className={BUTTON}
      >
        <ChevronUp size={22} />
      </button>
      <button
        type="button"
        aria-label="Next Reel"
        disabled={!canNext}
        onClick={onNext}
        className={BUTTON}
      >
        <ChevronDown size={22} />
      </button>
    </nav>
  );
}
