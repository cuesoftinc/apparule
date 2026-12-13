"use client";

// MediaTile — a cover tile: a still with a bottom scrim, a badge at each top
// corner and the title under it on the picture, the whole tile one link. The
// Live tile, the stream tile of Runways and Explore and the event tile of
// Events are this; each fills the slots. `fixed` is the 170 × 260 tile of a
// shelf, otherwise the tile is 3:4 and as wide as its grid cell.
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import type { ReactNode } from "react";
import { TILE_ASPECT } from "./tile-shape";

export interface MediaTileProps {
  href: string;
  /** The link's name where the tile's text alone does not read as one. */
  label?: string;
  cover?: string | null;
  sizes: string;
  fixed?: boolean;
  /** Top-left badge. */
  start?: ReactNode;
  /** Top-right badge. */
  end?: ReactNode;
  /** Title and meta, bottom-left. */
  foot?: ReactNode;
  testId?: string;
  kind?: string;
  className?: string;
}

export function MediaTile({
  href,
  label,
  cover,
  sizes,
  fixed = false,
  start,
  end,
  foot,
  testId,
  kind,
  className,
}: MediaTileProps) {
  return (
    <Link
      href={href}
      aria-label={label}
      data-testid={testId}
      data-kind={kind}
      className={clsx(
        "group relative isolate block min-w-0 cursor-pointer overflow-hidden rounded-2xl bg-immersive-card transition-transform duration-120 ease-standard active:scale-[0.99] motion-reduce:transition-none motion-reduce:active:scale-100",
        fixed ? "h-[260px] w-[170px] shrink-0" : clsx(TILE_ASPECT, "w-full"),
        className,
      )}
    >
      {cover ? (
        <Image
          src={cover}
          alt=""
          fill
          sizes={sizes}
          className="object-cover transition-transform duration-200 ease-standard group-hover:scale-[1.02] motion-reduce:transition-none motion-reduce:group-hover:scale-100"
        />
      ) : null}
      <div
        aria-hidden
        className="absolute inset-x-0 bottom-0 h-32 bg-gradient-to-t from-immersive-card via-immersive-card/70 to-transparent"
      />
      {start || end ? (
        <div className="absolute inset-x-2.5 top-2.5 flex items-start justify-between">
          <span>{start}</span>
          <span>{end}</span>
        </div>
      ) : null}
      {foot ? (
        <div className="absolute inset-x-2.5 bottom-2.5">{foot}</div>
      ) : null}
    </Link>
  );
}
