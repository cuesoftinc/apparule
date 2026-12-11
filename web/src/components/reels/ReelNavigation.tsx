"use client";

// ReelNavigation — Figma `Reel Navigation` 1080:20977: Previous and Next
// buttons on the right edge (wheel and arrow keys move too).
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { ChevronDown, ChevronUp } from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";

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
  const t = useT();
  return (
    <nav
      aria-label={t("Reel navigation")}
      className={clsx("flex flex-col gap-3", className)}
    >
      <Pressable
        type="button"
        aria-label={t("Previous Reel")}
        disabled={!canPrev}
        onClick={onPrev}
        className={BUTTON}
      >
        <ChevronUp size={22} />
      </Pressable>
      <Pressable
        type="button"
        aria-label={t("Next Reel")}
        disabled={!canNext}
        onClick={onNext}
        className={BUTTON}
      >
        <ChevronDown size={22} />
      </Pressable>
    </nav>
  );
}
