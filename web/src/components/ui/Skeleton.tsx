// Skeleton — design.md §8.2 (as built): kind line / avatar / media / card
// (§3 anatomy). MI-19: 1.2s linear shimmer, 8% white overlay; respects
// prefers-reduced-motion (static block).
import clsx from "clsx";
import { TILE_ASPECT } from "./tile-shape";

export type SkeletonKind = "line" | "avatar" | "media" | "tile" | "card";

export interface SkeletonProps {
  kind?: SkeletonKind;
  className?: string;
}

function Shimmer({
  className,
  kind,
  onMedia = false,
}: {
  className?: string;
  kind: string;
  onMedia?: boolean;
}) {
  return (
    <div
      data-kind={kind}
      aria-hidden="true"
      className={clsx(
        "relative overflow-hidden",
        onMedia ? "bg-media-track" : "bg-border",
        "after:absolute after:inset-0 after:-translate-x-full after:bg-gradient-to-r after:from-transparent after:via-white/8 after:to-transparent",
        "after:animate-[shimmer_1.2s_linear_infinite] motion-reduce:after:animate-none",
        className,
      )}
    />
  );
}

/** A bare shimmer block: the caller sets every dimension (layout-matched skeletons); `onMedia` takes the track colour for blocks drawn over a picture. */
export function SkeletonBlock({
  className,
  onMedia = false,
}: {
  className?: string;
  onMedia?: boolean;
}) {
  return <Shimmer kind="block" className={className} onMedia={onMedia} />;
}

export function Skeleton({ kind = "line", className }: SkeletonProps) {
  if (kind === "line") {
    return (
      <Shimmer
        kind={kind}
        className={clsx("h-4 w-full rounded-card", className)}
      />
    );
  }
  if (kind === "avatar") {
    return (
      <Shimmer
        kind={kind}
        className={clsx("size-11 rounded-pill", className)}
      />
    );
  }
  if (kind === "media") {
    return (
      <Shimmer
        kind={kind}
        className={clsx("aspect-square w-full", className)}
      />
    );
  }
  if (kind === "tile") {
    // The profile grid's portrait tile (Figma Reel Grid Tile, 129.67 x 172).
    return (
      <Shimmer kind={kind} className={clsx(TILE_ASPECT, "w-full", className)} />
    );
  }
  // card: Feed Post anatomy — header, 4:5 media, caption lines (MI-19)
  return (
    <div
      data-kind="card"
      aria-hidden="true"
      className={clsx("flex w-full max-w-[630px] flex-col", className)}
    >
      <div className="flex items-center gap-3 py-1 ps-4">
        <Shimmer kind="avatar" className="size-8 shrink-0 rounded-pill" />
        <div className="flex flex-col gap-1.5">
          <Shimmer kind="line" className="h-2.5 w-32 rounded-pill" />
          <Shimmer kind="line" className="h-2.5 w-20 rounded-pill" />
        </div>
      </div>
      <Shimmer
        kind="media"
        className="aspect-[4/5] w-full rounded-card max-md:rounded-none"
      />
      <div className="flex flex-col gap-2 px-4 pb-3 pt-3">
        <Shimmer kind="line" className="h-3 w-24 rounded-pill" />
        <Shimmer kind="line" className="h-3 w-3/4 rounded-pill" />
      </div>
    </div>
  );
}

/** One skeleton block: the same shimmer as Skeleton, sized by the caller. */
export function Bone({ className }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      className={clsx(
        "relative overflow-hidden bg-border/50",
        "after:absolute after:inset-0 after:-translate-x-full after:bg-gradient-to-r after:from-transparent after:via-white/8 after:to-transparent",
        "after:animate-[shimmer_1.2s_linear_infinite] motion-reduce:after:animate-none",
        className,
      )}
    />
  );
}
