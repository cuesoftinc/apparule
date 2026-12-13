"use client";

// ReelStateMessage — the empty, error and loading states of the stage
// (Figma `Reels · Empty`, `· Error`, `· Loading`). Text sits on the always
// dark ground, so it takes the on-media colours in both themes.
import clsx from "clsx";
import { ButtonLink } from "@/components/ui/Button";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { CircleAlert, Play } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import type { ReelsTab } from "@/models/entities/reel";
import { useT } from "@/i18n/I18nProvider";

/** One side action as ReelSideActions draws it: the 44 px circle and its count line under it. */
function ActionBone({
  onMedia,
  count = true,
}: {
  onMedia: boolean;
  count?: boolean;
}) {
  return (
    <div className="flex w-11 flex-col items-center gap-1">
      <SkeletonBlock onMedia={onMedia} className="size-11 rounded-pill" />
      {count ? (
        <span className="flex h-4 items-center">
          <SkeletonBlock onMedia={onMedia} className="h-2 w-5 rounded-pill" />
        </span>
      ) : null}
    </div>
  );
}

/** The six side actions (Like, Comment, Repost, Share, Save, More), where the rail draws them. */
function RailBones({ onMedia }: { onMedia: boolean }) {
  return (
    <div className="flex flex-col items-center gap-4">
      {[0, 1, 2, 3, 4].map((i) => (
        <ActionBone key={i} onMedia={onMedia} />
      ))}
      <ActionBone onMedia={onMedia} count={false} />
    </div>
  );
}

/** The rail beside the player on a wide screen, in the column the loaded rail takes. */
export function ReelsRailLoading() {
  return (
    <div
      aria-hidden="true"
      data-testid="reels-rail-loading"
      className="flex h-full shrink-0 flex-col justify-end"
    >
      <RailBones onMedia={false} />
    </div>
  );
}

/** The previous and next buttons, where ReelNavigation sits. */
export function ReelsNavLoading({ className }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      data-testid="reels-nav-loading"
      className={clsx("flex flex-col gap-3", className)}
    >
      <SkeletonBlock className="size-11 rounded-pill" />
      <SkeletonBlock className="size-11 rounded-pill" />
    </div>
  );
}

/**
 * The player while the Reels load: what ReelPlayer lays over the picture, in
 * the same places (the product chip, the author row with its Follow pill, the
 * caption, the audio line and the progress track above the foot), the sound
 * toggle, and on a phone the rail inside the player.
 */
export function ReelsLoading({ bleed = false }: { bleed?: boolean }) {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading Reels")}
      className="absolute inset-0"
    >
      {bleed ? (
        <div className="absolute bottom-[112px] end-2 flex flex-col items-center gap-3">
          <span className="grid size-11 place-items-center">
            <SkeletonBlock onMedia className="size-8 rounded-pill" />
          </span>
          <RailBones onMedia />
        </div>
      ) : (
        <span className="absolute end-1 top-[40%] grid size-11 place-items-center">
          <SkeletonBlock onMedia className="size-8 rounded-pill" />
        </span>
      )}
      <div className="absolute inset-x-0 bottom-[112px] max-w-[332px] pe-3 max-md:max-w-[300px]">
        <div className="px-page">
          <SkeletonBlock onMedia className="h-8 w-44 rounded-pill" />
        </div>
        <div className="mt-2 flex items-center gap-2 px-3">
          <SkeletonBlock onMedia className="size-8 shrink-0 rounded-pill" />
          <SkeletonBlock onMedia className="h-3 w-[100px] rounded-pill" />
          <SkeletonBlock onMedia className="h-7 w-[72px] rounded-pill" />
        </div>
        <div className="mt-2 flex flex-col px-page">
          <span className="flex h-[21px] items-center">
            <SkeletonBlock onMedia className="h-3 w-full rounded-pill" />
          </span>
          <span className="flex h-[21px] items-center">
            <SkeletonBlock onMedia className="h-3 w-3/4 rounded-pill" />
          </span>
        </div>
        <div className="mt-1.5 flex h-4 items-center gap-2 px-page">
          <SkeletonBlock onMedia className="size-3.5 shrink-0 rounded-sm" />
          <SkeletonBlock onMedia className="h-2.5 w-36 rounded-pill" />
        </div>
      </div>
      <div className="absolute inset-x-4 bottom-[102px] h-0.5 rounded-pill bg-media-track" />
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
    <div className="absolute inset-x-0 bottom-0 top-[76px] flex flex-col items-center justify-center gap-3 px-8 pb-19 text-center text-on-media max-md:pb-25">
      <span className="grid size-16 place-items-center rounded-pill bg-accent-tint text-accent-text">
        <Play size={26} />
      </span>
      <h2 className="font-display text-body-lg font-medium leading-[22px]">
        {following
          ? t("Nothing new from designers you follow")
          : t("No Reels yet")}
      </h2>
      <p className="max-w-[280px] text-body leading-[21px] text-on-media-soft">
        {following
          ? t("Reels from the designers you follow show up here.")
          : t("New Reels from designers show up here.")}
      </p>
      <ButtonLink
        kind="secondary"
        size="md"
        href="/dashboard/explore"
        className="w-40 transition-transform"
      >
        {following ? t("Find Designers") : t("Discover")}
      </ButtonLink>
    </div>
  );
}

export function ReelsError({ onRetry }: { onRetry: () => void }) {
  const t = useT();
  return (
    <div
      role="alert"
      className="absolute inset-x-0 bottom-0 top-[76px] flex flex-col items-center justify-center gap-3 px-8 pb-19 text-center text-on-media max-md:pb-25"
    >
      <span className="grid size-16 place-items-center rounded-pill bg-raised text-error">
        <CircleAlert size={26} />
      </span>
      <h2 className="font-display text-body-lg font-medium leading-[22px]">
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
