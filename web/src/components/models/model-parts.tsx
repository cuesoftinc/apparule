"use client";

// Model parts: the 3:4 discovery tile and its skeleton, the portfolio tile, the
// chip that names a tagged model, and the booking state pill. One tile shape
// at every width; only the column count changes.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { X } from "lucide-react";
import { Avatar } from "@/components/ui/Avatar";
import { PICTURE_GRID } from "@/components/ui/GridTile";
import { Skeleton } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import type {
  BookingState,
  ModelSummary,
  PortfolioItem,
} from "@/models/entities/modelling";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";

export const MODEL_GRID = `${PICTURE_GRID} grid-cols-2 md:grid-cols-3 lg:grid-cols-4 xl:grid-cols-5`;

export const modelHref = (username: string) =>
  `/dashboard/models/${encodeURIComponent(username)}`;

const SCRIM =
  "absolute inset-x-0 bottom-0 flex flex-col gap-0.5 bg-gradient-to-t from-black/70 to-transparent px-3 pb-3 pt-10 text-white";

export function ModelTile({ model }: { model: ModelSummary }) {
  const t = useT();
  const { person } = model;
  const line = [model.city, model.height_cm ? `${model.height_cm} cm` : null]
    .filter(Boolean)
    .join(" · ");
  return (
    <Link
      href={modelHref(person.username)}
      data-testid="model-tile"
      aria-label={`${person.display_name}${model.headline ? `, ${model.headline}` : ""}`}
      className={clsx(
        "group relative block w-full cursor-pointer overflow-hidden bg-border/30",
        "transition-opacity duration-120 ease-standard hover:opacity-95 active:opacity-90 motion-reduce:transition-none",
        "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-accent",
        TILE_ASPECT,
      )}
    >
      {model.cover_url ? (
        <Image
          src={model.cover_url}
          alt=""
          fill
          sizes="(max-width: 743px) 50vw, 300px"
          className="object-cover transition-transform duration-200 ease-standard group-hover:scale-[1.02] motion-reduce:transition-none motion-reduce:group-hover:scale-100"
        />
      ) : null}
      <span className={SCRIM}>
        <span className="truncate font-display text-body font-bold">
          {person.display_name}
        </span>
        {model.headline ? (
          <span className="truncate text-micro">{model.headline}</span>
        ) : null}
        {line ? (
          <span className="truncate text-micro opacity-80">{line}</span>
        ) : null}
        {!model.bookable ? (
          <span className="text-micro opacity-80">
            {t("Not taking bookings")}
          </span>
        ) : null}
      </span>
    </Link>
  );
}

/** The loading tile: the loaded tile's shape and grid, at the same count of columns. */
export function ModelTileSkeleton() {
  return <Skeleton kind="tile" className="rounded-none" />;
}

export function ModelGridSkeleton({ count = 10 }: { count?: number }) {
  return (
    <div aria-hidden data-testid="models-skeleton" className={MODEL_GRID}>
      {Array.from({ length: count }, (_, i) => (
        <ModelTileSkeleton key={i} />
      ))}
    </div>
  );
}

const KIND_LABEL = { walk: N_("Walk"), shoot: N_("Shoot") } as const;

/** One portfolio entry as a 3:4 tile with its kind, title and date. */
export function PortfolioTile({
  item,
  onRemove,
  onOpen,
}: {
  item: PortfolioItem;
  onRemove?: () => void;
  /** The tile opens its picture full screen. */
  onOpen?: () => void;
}) {
  const t = useT();
  const date = new Date(`${item.occurred_on}T00:00:00`).toLocaleDateString(
    pickLocale("en-GB"),
    { month: "short", year: "numeric" },
  );
  const shape = clsx(
    "relative block w-full overflow-hidden bg-border/30 text-start",
    TILE_ASPECT,
  );
  const body = (
    <>
      {item.media_url ? (
        <Image
          src={item.media_url}
          alt=""
          fill
          sizes="(max-width: 743px) 50vw, 300px"
          className="object-cover"
        />
      ) : null}
      <span className="absolute start-2 top-2 rounded-pill bg-black/55 px-2.5 py-1 text-micro font-semibold text-white">
        {KIND_LABEL[item.kind]}
      </span>
      <span className={SCRIM}>
        <span className="truncate font-display text-body font-bold">
          {item.title}
        </span>
        <span className="truncate text-micro opacity-80">{date}</span>
      </span>
    </>
  );
  if (onOpen) {
    return (
      <Pressable
        type="button"
        data-testid="portfolio-tile"
        aria-label={t("Open {title}", { title: item.title })}
        onClick={onOpen}
        className={clsx(
          shape,
          "cursor-pointer transition-opacity duration-120 ease-standard hover:opacity-95 active:opacity-90 motion-reduce:transition-none",
          "focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-accent",
        )}
      >
        {body}
      </Pressable>
    );
  }
  return (
    <div data-testid="portfolio-tile" className={shape}>
      {body}
      {onRemove ? (
        <Pressable
          type="button"
          aria-label={t("Remove {title}", { title: item.title })}
          onClick={onRemove}
          className="absolute end-2 top-2 grid size-9 cursor-pointer place-items-center rounded-pill bg-black/55 text-white transition-colors duration-120 ease-standard hover:bg-black/70 active:bg-black/80 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
        >
          <X size={18} aria-hidden />
        </Pressable>
      ) : null}
    </div>
  );
}

export function PortfolioGridSkeleton({ count = 6 }: { count?: number }) {
  return (
    <div aria-hidden data-testid="portfolio-skeleton" className={MODEL_GRID}>
      {Array.from({ length: count }, (_, i) => (
        <Skeleton key={i} kind="tile" className="rounded-none" />
      ))}
    </div>
  );
}

/** A tagged model on a post: avatar and name, linking to the portfolio. */
export function ModelChipLink({
  username,
  name,
  avatarUrl,
}: {
  username: string;
  name: string;
  avatarUrl: string | null;
}) {
  return (
    <Link
      href={modelHref(username)}
      data-testid="model-chip"
      className="inline-flex h-8 cursor-pointer items-center gap-1.5 rounded-pill bg-accent-tint ps-1 pe-3 text-micro font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
    >
      <Avatar size={32} src={avatarUrl} name={name} className="size-6" />
      {name}
    </Link>
  );
}

const STATE_STYLE: Record<BookingState, string> = {
  pending: "bg-tight-tint text-warn-text",
  accepted: "bg-fits-tint text-success-text",
  declined: "bg-error/14 text-error",
  cancelled: "bg-raised text-text-2-text",
};

const STATE_LABEL: Record<BookingState, string> = {
  pending: N_("Pending"),
  accepted: "Accepted",
  declined: N_("Declined"),
  cancelled: N_("Cancelled"),
};

export function BookingStatePill({ state }: { state: BookingState }) {
  return (
    <span
      data-testid="booking-state"
      data-state={state}
      className={clsx(
        "inline-flex h-6 items-center rounded-pill px-2.5 text-micro font-semibold",
        STATE_STYLE[state],
      )}
    >
      {STATE_LABEL[state]}
    </span>
  );
}
