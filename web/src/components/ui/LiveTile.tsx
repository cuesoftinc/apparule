"use client";

// LiveTile — Figma "Live Tile" (170 × 260, radius lg): cover photo, bottom
// scrim, top-left badge (LIVE, the start time or Replay), top-right viewer
// count (live and replay), host avatar with name and title bottom-left.
// The viewer chip and badges are display only; the whole tile is the link.
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { CalendarDays, Eye } from "@/components/icons";
import { formatCount } from "@/lib/format";
import { Avatar } from "./Avatar";
import { Skeleton } from "./Skeleton";
import { useT } from "@/i18n/I18nProvider";

export type LiveTileKind = "live" | "upcoming" | "replay";

export interface LiveTileProps {
  kind?: LiveTileKind;
  coverUrl?: string | null;
  hostName?: string;
  hostAvatarUrl?: string | null;
  title?: string;
  /** Watching now (live) or total views (replay). */
  viewers?: number;
  /** The start time of an upcoming stream ("Sat 5 Dec · 7 PM"). */
  startsLabel?: string;
  href?: string;
  skeleton?: boolean;
  className?: string;
}

const CHIP =
  "flex h-6 items-center gap-1 rounded-pill px-2 text-micro font-semibold text-on-media";

export function LiveTile({
  kind = "live",
  coverUrl,
  hostName = "",
  hostAvatarUrl,
  title = "",
  viewers,
  startsLabel,
  href = "#",
  skeleton = false,
  className,
}: LiveTileProps) {
  const t = useT();
  if (skeleton) {
    return (
      <Skeleton
        kind="media"
        className={clsx("h-[260px] w-[170px] shrink-0 rounded-2xl", className)}
      />
    );
  }
  return (
    <Link
      href={href}
      data-kind={kind}
      data-testid="live-tile"
      aria-label={t("{kind}: {title} by {host}", {
        kind:
          kind === "live"
            ? t("Live now")
            : kind === "upcoming"
              ? t("Upcoming")
              : t("Replay"),
        title,
        host: hostName,
      })}
      className={clsx(
        "group relative block h-[260px] w-[170px] shrink-0 cursor-pointer overflow-hidden rounded-2xl bg-border/30",
        "transition-transform duration-120 ease-standard active:scale-[0.98] motion-reduce:transition-none motion-reduce:active:scale-100",
        className,
      )}
    >
      {coverUrl ? (
        <Image
          src={coverUrl}
          alt=""
          fill
          sizes="170px"
          className="object-cover transition-transform duration-120 ease-standard group-hover:scale-[1.03] motion-reduce:transition-none motion-reduce:group-hover:scale-100"
        />
      ) : null}
      <span className="pointer-events-none absolute inset-x-0 bottom-0 h-[120px] bg-gradient-to-b from-scrim/0 to-scrim" />
      {kind === "upcoming" ? (
        <span aria-hidden className={clsx(CHIP, "absolute start-2 top-2 bg-scrim")}>
          <CalendarDays size={12} aria-hidden />
          {startsLabel}
        </span>
      ) : (
        <span
          aria-hidden
          className={clsx(
            CHIP,
            "absolute start-2 top-2",
            kind === "live" ? "bg-live" : "bg-scrim",
          )}
        >
          <span aria-hidden className="size-1.5 rounded-pill bg-on-media" />
          {kind === "live" ? t("LIVE") : t("Replay")}
        </span>
      )}
      {kind !== "upcoming" && viewers !== undefined ? (
        <span aria-hidden className={clsx(CHIP, "absolute end-2 top-2 bg-scrim")}>
          <Eye size={14} aria-hidden />
          <span className="tnum">{formatCount(viewers)}</span>
        </span>
      ) : null}
      <span aria-hidden className="absolute bottom-3 start-2.5 flex items-center gap-2">
        <Avatar size={32} name={hostName} src={hostAvatarUrl} />
        <span className="flex w-[112px] flex-col text-micro text-on-media">
          <span className="truncate font-semibold">{hostName}</span>
          <span className="truncate">{title}</span>
        </span>
      </span>
    </Link>
  );
}
