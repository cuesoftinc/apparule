"use client";

// PostCard — Figma "Feed Post" (Layout Regular, 630 px column): header (ring
// avatar, name + "city · Made to Measure", menu) · media (radius md, 4:5,
// carousel MI-4) · actions (Like, Comment, Repost, Share with counts, Save) ·
// price row (price, "about ₦", Fits You badge, request button) · caption ·
// comments row · age. Sponsored cards carry a chip on the media and no
// repost control; Following-tab reposts add a "Reposted by" line. MI-1:
// double-tap / double-click media → 96px heart burst + like.
// Entity-navigation rule: surfaces pass authorHref so names are real links.
import { ButtonLink } from "./Button";
import { Button } from "./Button";
import { Pressable } from "./Pressable";
import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import {
  Check,
  ChevronLeft,
  ChevronRight,
  Heart,
  Megaphone,
  Repeat2,
  Shirt,
} from "@/components/icons";
import type { Post } from "@/models";
import { useFxRates } from "@/controllers/use-fx-rates";
import { ModelChips } from "@/components/models/ModelChips";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { approxIn, formatAgoPhrase, formatMoney } from "@/lib/format";
import { AutoplayVideo } from "@/components/media/AutoplayVideo";
import { MenuGlyph } from "@/components/icons/MenuGlyph";
import { ActionRow } from "./ActionRow";
import { Avatar } from "./Avatar";
import { Skeleton } from "./Skeleton";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export interface PostCardProps {
  post?: Post;
  /** skeleton state renders the placeholder anatomy (MI-19). */
  skeleton?: boolean;
  /**
   * Eager-load the media with fetchpriority=high — reserved for the one
   * above-the-fold LCP candidate (the hero phone mock's first feed post).
   */
  mediaPriority?: boolean;
  /** next/image `sizes` override for scaled contexts (e.g. the hero mock). */
  mediaSizes?: string;
  /**
   * Designer-profile href — renders the header avatar+name and the caption's
   * leading name as real anchors. Omit in pointer-inert contexts.
   */
  authorHref?: string;
  /** The designer has an unseen story: the header avatar shows the ring. */
  storyRing?: boolean;
  onToggleLike?: () => void;
  onToggleSave?: () => void;
  onToggleRepost?: () => void;
  onRequest?: () => void;
  /** Try On route for the post; the action shows only when the post is try_on_ready (R16). */
  tryOnHref?: string;
  onComment?: () => void;
  onShare?: () => void;
  onOverflow?: () => void;
  /** A single tap or click on the picture (opens the post). */
  onOpen?: () => void;
  /** From 1024 the text shares the media's left and right edge, as in a feed column. */
  flush?: boolean;
  className?: string;
}

export function PostCard({
  post,
  skeleton = false,
  mediaPriority = false,
  mediaSizes = "(max-width: 1023px) 100vw, 630px",
  authorHref,
  storyRing = false,
  onToggleLike,
  onToggleSave,
  onToggleRepost,
  onRequest,
  tryOnHref,
  onComment,
  onShare,
  onOverflow,
  onOpen,
  flush = false,
  className,
}: PostCardProps) {
  const t = useT();
  const touch = useMediaQuery("(pointer: coarse)");
  const buttonSize = touch ? "md" : "sm";
  const gutter = flush ? "px-4 lg:px-0" : "px-4";
  const [slide, setSlide] = useState(0);
  const [bigHeart, setBigHeart] = useState(false);
  const [captionOpen, setCaptionOpen] = useState(false);
  const lastTap = useRef(0);
  const openTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const heartTimer = useRef<ReturnType<typeof setTimeout> | undefined>(
    undefined,
  );
  useEffect(
    () => () => {
      clearTimeout(heartTimer.current);
      if (openTimer.current) clearTimeout(openTimer.current);
    },
    [],
  );
  const viewerCurrency = useViewerCurrency();
  const rates = useFxRates();

  if (skeleton || !post) {
    return <Skeleton kind="card" className={className} />;
  }

  const media = post.media;
  const sponsored = post.sponsored !== undefined;
  const name = post.designer.display_name;
  const subline = [
    sponsored ? "Sponsored" : post.designer.city,
    "Made to Measure",
  ]
    .filter(Boolean)
    .join(" · ");
  const approx =
    post.base_price_cents !== null
      ? approxIn(post.base_price_cents, post.currency, viewerCurrency, rates)
      : null;

  // MI-1 double-tap to like (double-click on desktop): heart burst + fill.
  const handleMediaTap = () => {
    const now = Date.now();
    if (openTimer.current) {
      clearTimeout(openTimer.current);
      openTimer.current = null;
    }
    if (now - lastTap.current < 300) {
      if (!post.liked) onToggleLike?.();
      setBigHeart(true);
      clearTimeout(heartTimer.current);
      heartTimer.current = setTimeout(() => setBigHeart(false), 700);
    } else if (onOpen) openTimer.current = setTimeout(onOpen, 300);
    lastTap.current = now;
  };

  const avatar = (
    <span className="grid size-8 shrink-0 place-items-center">
      <Avatar
        size={32}
        name={name}
        src={post.designer.avatar_url}
        ring={storyRing ? "gradient" : "none"}
      />
    </span>
  );

  return (
    <article
      data-testid="post-card"
      className={clsx(
        "flex w-full max-w-[630px] flex-col bg-bg",
        flush && "max-lg:max-w-none",
        className,
      )}
    >
      {post.reposted_by ? (
        <p
          data-testid="reposted-by"
          className={clsx(
            "flex items-center gap-1.5 pb-1 pt-3 text-micro text-text-2",
            flush ? "px-card lg:px-0" : "px-card",
          )}
        >
          <Repeat2 size={14} aria-hidden />
          {t("Reposted by")} {post.reposted_by.account.display_name}
          {post.reposted_by.others > 0
            ? ` ${t(
                post.reposted_by.others === 1
                  ? "and 1 other"
                  : "and {count} others",
                { count: post.reposted_by.others },
              )}`
            : ""}
        </p>
      ) : null}
      <header
        className={clsx(
          "flex items-center gap-2.5 py-1.5 ps-4 pe-0.5",
          flush && "lg:ps-0 lg:-me-4",
        )}
      >
        {authorHref ? (
          <Link
            href={authorHref}
            data-testid="post-author-link"
            className="flex min-w-0 flex-1 items-center gap-2.5"
          >
            {avatar}
            <span className="flex min-w-0 flex-col">
              <span className="truncate font-display text-body font-semibold text-text">
                {name}
              </span>
              <span className="truncate text-micro text-text-2">{subline}</span>
            </span>
          </Link>
        ) : (
          <div className="flex min-w-0 flex-1 items-center gap-2.5">
            {avatar}
            <span className="flex min-w-0 flex-col">
              <span className="truncate font-display text-body font-semibold text-text">
                {name}
              </span>
              <span className="truncate text-micro text-text-2">{subline}</span>
            </span>
          </div>
        )}
        <Pressable
          type="button"
          aria-label={t("More options")}
          onClick={onOverflow}
          className="grid min-h-11 min-w-11 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          <MenuGlyph />
        </Pressable>
      </header>

      {/* The onClick is the MI-1 double-tap GESTURE zone, not a control: the
          accessible like path is the ActionRow heart. */}
      <div
        className={clsx(
          "relative aspect-[4/5] w-full select-none overflow-hidden rounded-card bg-border/30",
          flush ? "max-lg:rounded-none" : "max-md:rounded-none",
        )}
        onClick={handleMediaTap}
        data-testid="post-media"
      >
        {post.playback?.state === "ready" && post.playback.manifest_url ? (
          <AutoplayVideo
            manifest={post.playback.manifest_url}
            poster={post.playback.poster_url ?? media[0]?.url}
            label={media[0]?.alt_text || post.caption}
            sizes={mediaSizes}
          />
        ) : (
          <Image
            src={media[Math.min(slide, media.length - 1)]?.url ?? ""}
            alt={media[Math.min(slide, media.length - 1)]?.alt_text ?? ""}
            fill
            priority={mediaPriority}
            fetchPriority={mediaPriority ? "high" : undefined}
            sizes={mediaSizes}
            className="object-cover"
          />
        )}
        {bigHeart ? (
          <span className="pointer-events-none absolute inset-0 grid place-items-center">
            <Heart
              size={96}
              data-testid="big-heart"
              filled
              className="text-white drop-shadow-lg animate-[big-heart_700ms_var(--ap-ease-standard)_forwards] motion-reduce:animate-none"
            />
          </span>
        ) : null}
        {sponsored ? (
          <span
            data-testid="sponsored-chip"
            className="absolute bottom-4 start-4 flex h-8 items-center gap-1.5 rounded-pill bg-media-pill px-3 text-micro font-semibold text-on-media"
          >
            <Megaphone size={14} aria-hidden />

            {t("Sponsored")}
          </span>
        ) : null}
        {media.length > 1 ? (
          <>
            <span
              data-testid="carousel-count"
              className="tnum absolute end-3 top-3 flex h-[22px] items-center rounded-pill bg-media-pill px-2 text-micro font-semibold text-on-media"
            >
              {slide + 1}/{media.length}
            </span>
            {slide > 0 ? (
              <Pressable
                type="button"
                aria-label={t("Previous image")}
                onClick={(e) => {
                  e.stopPropagation();
                  setSlide((s) => s - 1);
                }}
                className="absolute start-2 top-1/2 grid size-7 -translate-y-1/2 place-items-center rounded-pill bg-bg-elev/90 text-text shadow-sm hover:bg-bg-elev active:bg-raised"
              >
                <ChevronLeft size={16} />
              </Pressable>
            ) : null}
            {slide < media.length - 1 ? (
              <Pressable
                type="button"
                aria-label={t("Next image")}
                onClick={(e) => {
                  e.stopPropagation();
                  setSlide((s) => s + 1);
                }}
                className="absolute end-2 top-1/2 grid size-7 -translate-y-1/2 place-items-center rounded-pill bg-bg-elev/90 text-text shadow-sm hover:bg-bg-elev active:bg-raised"
              >
                <ChevronRight size={16} />
              </Pressable>
            ) : null}
          </>
        ) : null}
      </div>

      {media.length > 1 ? (
        <div
          data-testid="carousel-dots"
          className="flex w-full justify-center gap-1 pt-2.5"
        >
          {media.map((m, i) => (
            <span
              key={m.id}
              className={clsx(
                "rounded-pill transition-all duration-120 ease-standard motion-reduce:transition-none",
                i === slide ? "size-1.5 bg-accent" : "size-1 bg-border",
              )}
            />
          ))}
        </div>
      ) : null}

      <ActionRow
        liked={post.liked}
        saved={post.saved}
        reposted={post.reposted}
        likeCount={post.like_count}
        commentCount={post.comment_count}
        repostCount={post.repost_count ?? 0}
        shareCount={post.share_count ?? 0}
        hideRepost={sponsored}
        onToggleLike={() => onToggleLike?.()}
        onToggleSave={() => onToggleSave?.()}
        onToggleRepost={onToggleRepost}
        onComment={onComment}
        onShare={onShare}
        className={flush ? "px-2 lg:-mx-4" : "px-2"}
      />

      <div
        className={clsx(
          "flex flex-wrap items-center gap-x-3 gap-y-2 pb-3 pt-2",
          gutter,
        )}
      >
        <span className="tnum font-display text-body-lg font-semibold text-text">
          {post.base_price_cents !== null
            ? formatMoney(post.base_price_cents, post.currency)
            : t("Quote on request")}
        </span>
        {approx ? (
          <span className="text-micro text-text-2">{approx}</span>
        ) : null}
        {post.fits_you ? (
          <span
            data-testid="fits-badge"
            className="flex items-center gap-1.5 rounded-pill bg-fits-tint px-3 py-1 text-micro font-semibold text-fits"
          >
            <Check size={14} aria-hidden />

            {t("Fits You")}
          </span>
        ) : null}
        {post.try_on_ready && tryOnHref ? (
          <ButtonLink
            kind="secondary"
            size={buttonSize}
            href={tryOnHref}
            data-testid="try-on-action"
            className="ms-auto gap-1.5"
          >
            <Shirt size={14} aria-hidden />

            {tNow("Try On")}
          </ButtonLink>
        ) : null}
        {onRequest ? (
          <Button
            kind="secondary"
            size={buttonSize}
            type="button"
            onClick={onRequest}
            className={clsx(post.try_on_ready && tryOnHref ? "" : "ms-auto")}
          >
            {t("Request This Outfit")}
          </Button>
        ) : null}
      </div>

      <div className={gutter}>
        <p
          className={clsx(
            "text-body text-text",
            !captionOpen && "line-clamp-2",
          )}
        >
          {authorHref ? <Link href={authorHref}>{name}</Link> : name}{" "}
          {post.caption}
          {!captionOpen && post.caption.length > 80 ? (
            <>
              {" "}
              <Pressable
                type="button"
                onClick={() => setCaptionOpen(true)}
                className="cursor-pointer text-text-2"
              >
                {t("more")}
              </Pressable>
            </>
          ) : null}
        </p>
      </div>
      <ModelChips models={post.model_tags} className={clsx(gutter, "pt-2")} />
      {post.comment_count > 0 ? (
        <div className={clsx("flex min-h-11 items-center", gutter)}>
          <Pressable
            type="button"
            onClick={onComment}
            className="cursor-pointer text-body text-text-2"
          >
            {t("View all")} {post.comment_count} {t("comments")}
          </Pressable>
        </div>
      ) : null}
      <div className={clsx("pb-7", gutter)}>
        {/* relative timestamps are computed at render time and may differ
            between server and client by design */}
        <time
          dateTime={post.created_at}
          suppressHydrationWarning
          className="text-micro text-text-2"
        >
          {formatAgoPhrase(post.created_at)}
        </time>
      </div>
    </article>
  );
}
