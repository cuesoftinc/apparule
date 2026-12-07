"use client";

// GridTile — design.md §8.2b: ratio 1:1 · state default / hover-stats
// (♥ + 💬 counts overlay, 120ms fade) / skeleton · corner badge: none /
// carousel. Explore masonry + profile grids. Profile grids use the portrait
// tile of the Figma Reel Grid Tile (129.67 x 172): a Reel draws its view count
// in a glass chip at the bottom left, a repost its glyph at the top right.
import clsx from "clsx";
import Image from "next/image";
import {
  Camera,
  Copy,
  Heart,
  MessageCircle,
  Play,
  Repeat2,
} from "lucide-react";
import { formatCount } from "@/lib/format";
import { Skeleton } from "./Skeleton";

export interface GridTileProps {
  src?: string;
  alt?: string;
  likeCount?: number;
  commentCount?: number;
  carousel?: boolean;
  /** The profile grid's 129.67 x 172 portrait tile instead of the square. */
  portrait?: boolean;
  /** A Reel: the view count chip at the bottom left. */
  views?: number;
  /** Shown on the Reposts tab: the repost glyph at the top right. */
  reposted?: boolean;
  skeleton?: boolean;
  /** The caller sets the height (Discover's fixed-height tiles); drops the 1:1 box. */
  fill?: boolean;
  onClick?: () => void;
  className?: string;
}

export function GridTile({
  src,
  alt = "",
  likeCount = 0,
  commentCount = 0,
  carousel = false,
  portrait = false,
  views,
  reposted = false,
  skeleton = false,
  fill = false,
  onClick,
  className,
}: GridTileProps) {
  if (skeleton) {
    return (
      <Skeleton
        kind={portrait ? "tile" : "media"}
        className={clsx(portrait ? "rounded-[4px]" : "rounded-none", className)}
      />
    );
  }
  return (
    <button
      type="button"
      onClick={onClick}
      aria-label={alt || undefined}
      data-carousel={carousel || undefined}
      className={clsx(
        "group relative block w-full cursor-pointer overflow-hidden bg-border/30",
        !fill && (portrait ? "aspect-[129.667/172]" : "aspect-square"),
        className,
      )}
    >
      {src ? (
        <Image
          src={src}
          alt={alt}
          fill
          sizes="(max-width: 768px) 33vw, 300px"
          className="object-cover"
        />
      ) : (
        // Figma master (86:984): media-less default shows a camera glyph
        <span className="absolute inset-0 grid place-items-center text-text-2">
          <Camera size={24} aria-hidden />
        </span>
      )}
      {carousel || reposted ? (
        <span className="absolute right-2 top-2 flex flex-col items-end gap-1.5 text-white drop-shadow">
          {reposted ? (
            <span data-testid="repost-badge">
              <Repeat2 size={16} aria-hidden />
            </span>
          ) : null}
          {carousel ? (
            <span data-testid="carousel-badge">
              <Copy size={16} className="scale-x-[-1]" aria-hidden />
            </span>
          ) : null}
        </span>
      ) : null}
      {views !== undefined ? (
        <span
          data-testid="views-chip"
          className="absolute bottom-2 left-2 flex items-center gap-1 rounded-pill bg-media-pill px-2 py-1 text-micro font-semibold text-on-media"
        >
          <Play size={12} aria-hidden />
          {formatCount(views)}
          <span className="sr-only"> views</span>
        </span>
      ) : null}
      {/* hover-stats overlay — 120ms fade */}
      <span
        data-testid="hover-stats"
        className={clsx(
          "absolute inset-0 flex items-center justify-center gap-6 bg-black/50 text-white",
          "opacity-0 transition-opacity duration-120 ease-standard group-hover:opacity-100 group-focus-visible:opacity-100",
          "motion-reduce:transition-none",
        )}
      >
        <span className="tnum flex items-center gap-1.5 font-semibold">
          <Heart size={18} className="fill-white" /> {formatCount(likeCount)}
        </span>
        <span className="tnum flex items-center gap-1.5 font-semibold">
          <MessageCircle size={18} className="fill-white" />{" "}
          {formatCount(commentCount)}
        </span>
      </span>
    </button>
  );
}
