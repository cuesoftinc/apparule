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
  // card: the Feed Post anatomy at the loaded card's own heights (MI-19): the
  // 56 px header, the 4:5 media, the 44 px action row, the 56 px price row,
  // the caption line, the comments link and the age.
  return (
    <div
      data-kind="card"
      aria-hidden="true"
      className={clsx("flex w-full max-w-[630px] flex-col", className)}
    >
      <div className="flex h-14 items-center gap-2.5 px-4 lg:px-0">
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
      <div className="flex h-11 items-center gap-6 px-4 lg:px-0">
        {[0, 1, 2, 3].map((i) => (
          <Shimmer key={i} kind="line" className="h-5 w-9 rounded-pill" />
        ))}
        <Shimmer kind="line" className="ms-auto size-5 rounded-pill" />
      </div>
      <div className="flex h-14 items-center gap-3 px-4 lg:px-0">
        <Shimmer kind="line" className="h-[22px] w-16 rounded-pill" />
        <Shimmer kind="line" className="h-3 w-14 rounded-pill" />
        <Shimmer kind="line" className="ms-auto h-9 w-[137px] rounded-pill" />
      </div>
      <div className="flex h-5 items-center px-4 lg:px-0">
        <Shimmer kind="line" className="h-3 w-3/4 rounded-pill" />
      </div>
      <div className="flex h-11 items-center px-4 lg:px-0">
        <Shimmer kind="line" className="h-3 w-32 rounded-pill" />
      </div>
      <div className="flex h-[49px] items-start px-4 pt-1 lg:px-0">
        <Shimmer kind="line" className="h-2.5 w-10 rounded-pill" />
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

/** A text line's box at its line height, holding a bone of the given width (Figma Skeleton line: 12px tall, fully round). */
export function LineBone({ line, bone }: { line: string; bone: string }) {
  return (
    <span className={clsx("flex items-center", line)}>
      <Bone className={clsx("h-3 rounded-pill", bone)} />
    </span>
  );
}

/** Avatar rows loading: a 40 or 44 px circle, two lines and an optional trailing block. */
export function AvatarRowsSkeleton({
  count,
  avatar = "size-11",
  trailing = "none",
  rowClassName,
  className,
  lines = ["w-full", "w-24"],
  testId,
}: {
  count: number;
  avatar?: "size-10" | "size-11";
  trailing?: "none" | "chip";
  /** Row height and gap. */
  rowClassName?: string;
  className?: string;
  /** Widths of the two lines. */
  lines?: [string, string];
  testId?: string;
}) {
  return (
    <ul aria-hidden data-testid={testId} className={className}>
      {Array.from({ length: count }, (_, i) => (
        <li key={i} className={clsx("flex items-center gap-3", rowClassName)}>
          <SkeletonBlock className={clsx(avatar, "shrink-0 rounded-pill")} />
          <span className="flex min-w-0 flex-1 flex-col gap-2">
            <SkeletonBlock className={clsx("h-3 rounded-pill", lines[0])} />
            <SkeletonBlock className={clsx("h-3 rounded-pill", lines[1])} />
          </span>
          {trailing === "chip" ? (
            <SkeletonBlock className="h-8 w-20 rounded-pill" />
          ) : null}
        </li>
      ))}
    </ul>
  );
}

/** Queue rows loading: a title, a meta line and a body line over a trailing action block (the admin queues). */
export function TextRowsSkeleton({ label }: { label: string }) {
  return (
    <div role="status" aria-busy="true" aria-label={label}>
      {[0, 1, 2].map((i) => (
        <div
          key={i}
          className="flex flex-col gap-2 border-b border-border py-4 md:flex-row md:items-start md:gap-4"
        >
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-4 w-48 rounded-pill" />
            <Bone className="h-3 w-72 rounded-pill" />
            <Bone className="h-4 w-full max-w-md rounded-pill" />
          </div>
          <Bone className="h-9 w-40 rounded-card" />
        </div>
      ))}
    </div>
  );
}
