"use client";

// ReelStateMessage — the empty, error and loading states of the stage
// (Figma `Reels · Empty`, `· Error`, `· Loading`). Text sits on the always
// dark ground, so it takes the on-media colours in both themes.
import { CircleAlert, Play } from "lucide-react";
import Link from "next/link";
import { Button } from "@/components/ui/Button";
import type { ReelsTab } from "@/models/entities/reel";
import { useT } from "@/i18n/I18nProvider";

export function ReelsLoading() {
  const t = useT();
  const bone =
    "animate-pulse rounded-pill bg-white/15 motion-reduce:animate-none";
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading Reels")}
      className="absolute inset-0"
    >
      <div className="absolute bottom-[187px] start-4 end-16 max-md:bottom-[164px]">
        <div className="flex items-center gap-3">
          <span className={`size-11 ${bone}`} />
          <div className="flex flex-col gap-2">
            <span className={`h-3 w-[120px] ${bone}`} />
            <span className={`h-3 w-20 ${bone}`} />
          </div>
        </div>
        <div className="mt-[26px] flex flex-col gap-2">
          <span className={`h-3 w-[268px] ${bone}`} />
          <span className={`h-3 w-[200px] ${bone}`} />
        </div>
      </div>
      <div className="absolute bottom-[245px] end-4 flex flex-col gap-4 max-md:bottom-[157px]">
        {[0, 1, 2, 3, 4].map((i) => (
          <span key={i} className={`size-11 ${bone}`} />
        ))}
      </div>
    </div>
  );
}

// Empty and error sit on the player's middle on every width: below the
// 76 px header, with the same room kept at the foot (more on a phone, where
// the floating tab bar covers the player's bottom).
export function ReelsEmpty({ tab }: { tab: ReelsTab }) {
  const t = useT();
  const following = tab === "following";
  return (
    <div className="absolute inset-x-0 bottom-0 top-[76px] flex flex-col items-center justify-center gap-3 px-8 pb-[76px] text-center text-on-media max-md:pb-[100px]">
      <span className="grid size-16 place-items-center rounded-pill bg-accent-tint text-accent-text">
        <Play size={26} />
      </span>
      <h2 className="font-display text-[18px] font-medium leading-[22px]">
        {following
          ? t("Follow designers to see their Reels")
          : t("No Reels yet")}
      </h2>
      <p className="max-w-[280px] text-body leading-[21px] text-on-media-soft">
        {following
          ? t("Reels from the designers you follow show up here.")
          : t("New Reels from designers show up here.")}
      </p>
      <Link
        href="/dashboard/explore"
        className="inline-flex h-11 w-40 items-center justify-center rounded-card bg-raised text-body font-semibold text-text transition-transform duration-120 ease-standard hover:bg-hover active:scale-[0.98] motion-reduce:transition-none"
      >
        {following ? t("Find Designers") : t("Discover")}
      </Link>
    </div>
  );
}

export function ReelsError({ onRetry }: { onRetry: () => void }) {
  const t = useT();
  return (
    <div
      role="alert"
      className="absolute inset-x-0 bottom-0 top-[76px] flex flex-col items-center justify-center gap-3 px-8 pb-[76px] text-center text-on-media max-md:pb-[100px]"
    >
      <span className="grid size-16 place-items-center rounded-pill bg-raised text-error">
        <CircleAlert size={26} />
      </span>
      <h2 className="font-display text-[18px] font-medium leading-[22px]">
        {t("Couldn’t load Reels")}
      </h2>
      <p className="max-w-[280px] text-body leading-[21px] text-on-media-soft">
        {t("Check your connection and try again.")}
      </p>
      <Button onClick={onRetry} className="w-40">
        {t("Try Again")}
      </Button>
    </div>
  );
}
