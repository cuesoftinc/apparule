"use client";

// ReelCard — RL6 `Feed · Reel Card` (Figma 1080:26372…): a Reel inline in the
// feed, muted and autoplaying while on screen, with a Sound Toggle, the action
// row, the price and the caption. The Sponsored variant carries the chip and
// never a Repost control (SI-6). Loading mirrors the loaded layout; an error
// reads "Couldn't load this Reel", a failed clip "Tap to retry".
import { Pressable } from "@/components/ui/Pressable";
import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import {
  CircleAlert,
  Heart,
  Megaphone,
  MessageCircle,
  Repeat2,
  Send,
  Volume2,
  VolumeX,
} from "@/components/icons";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { formatCount, formatMoney } from "@/lib/format";
import type { Reel } from "@/models/entities/reel";
import { HangerIcon } from "@/components/icons/HangerIcon";
import { truncateCaption } from "./ReelPlayer";
import { HlsVideo } from "@/components/media/HlsVideo";
import { useHlsSupported } from "@/components/media/use-hls";
import { usePrefersReducedMotion } from "./use-media-query";
import { useT } from "@/i18n/I18nProvider";

export interface ReelCardProps {
  reel?: Reel;
  state?: "ready" | "loading" | "error";
  onLike?: () => void;
  onComment?: () => void;
  onRepost?: () => void;
  onShare?: () => void;
  onSave?: () => void;
  onRetry?: () => void;
  className?: string;
}

function CountButton({
  label,
  count,
  pressed,
  onClick,
  children,
}: {
  label: string;
  count?: number;
  pressed?: boolean;
  onClick?: () => void;
  children: React.ReactNode;
}) {
  return (
    <Pressable
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      onClick={onClick}
      className="inline-flex h-11 items-center gap-2 rounded-card px-1 text-body-lg font-medium text-text transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none motion-reduce:active:scale-100"
    >
      {children}
      {count !== undefined ? (
        <span className="tabular-nums">{formatCount(count)}</span>
      ) : null}
    </Pressable>
  );
}

export function ReelCard({
  reel,
  state = "ready",
  onLike,
  onComment,
  onRepost,
  onShare,
  onSave,
  onRetry,
  className,
}: ReelCardProps) {
  const t = useT();
  const reduced = usePrefersReducedMotion();
  const [muted, setMuted] = useState(true);
  const [clipFailed, setClipFailed] = useState(false);
  const [expanded, setExpanded] = useState(false);
  const mediaRef = useRef<HTMLDivElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const manifest =
    reel?.playback.state === "ready" ? reel.playback.manifest_url : undefined;

  const supported = useHlsSupported();
  const useVideo = Boolean(manifest) && supported;

  // Plays only while at least half of it is on screen.
  useEffect(() => {
    const el = mediaRef.current;
    const video = videoRef.current;
    if (!el || !video || !useVideo || reduced) return;
    const observer = new IntersectionObserver(
      ([entry]) => {
        if (entry?.isIntersecting && entry.intersectionRatio >= 0.5) {
          void video.play().catch(() => undefined);
        } else {
          video.pause();
        }
      },
      { threshold: [0, 0.5, 1] },
    );
    observer.observe(el);
    return () => observer.disconnect();
  }, [useVideo, reduced]);

  if (state === "loading" || !reel) {
    return (
      <article
        aria-busy="true"
        aria-label={t("Loading Reel")}
        className={clsx("w-full bg-bg-elev", className)}
      >
        <div className="flex items-center gap-3 px-page py-3">
          <Skeleton kind="avatar" className="size-14" />
          <div className="flex flex-1 flex-col gap-2">
            <Skeleton className="h-3 w-40" />
            <Skeleton className="h-3 w-28" />
          </div>
        </div>
        <SkeletonBlock className="aspect-[4/5] w-full" />
        <div className="flex gap-4 px-page py-3">
          <Skeleton kind="avatar" className="size-9" />
          <Skeleton kind="avatar" className="size-9" />
          <Skeleton kind="avatar" className="size-9" />
        </div>
        <div className="flex flex-col gap-2 px-page pb-4">
          <Skeleton className="h-4 w-[300px] max-w-full" />
          <Skeleton className="h-4 w-[210px] max-w-full" />
        </div>
      </article>
    );
  }

  if (state === "error") {
    return (
      <div
        role="alert"
        className={clsx(
          "flex w-full flex-col items-center gap-3 px-8 pt-12 text-center",
          className,
        )}
      >
        <span className="grid size-16 place-items-center rounded-pill bg-raised text-error">
          <CircleAlert size={26} />
        </span>
        <h2 className="font-display text-body-lg font-semibold">
          {t("Couldn’t load this Reel")}
        </h2>
        <p className="text-caption text-text-2">
          {t("Check your connection and try again.")}
        </p>
        <Button onClick={onRetry}>{t("Try Again")}</Button>
      </div>
    );
  }

  const sponsored = Boolean(reel.sponsored);
  const designer = reel.designer;
  const caption = truncateCaption(reel.caption ?? "");
  const price = reel.price
    ? formatMoney(reel.price.amount_minor, reel.price.currency)
    : null;
  const poster = reel.playback.poster_url ?? "";

  return (
    <article
      data-sponsored={sponsored || undefined}
      className={clsx("w-full bg-bg-elev", className)}
    >
      <header className="flex items-center gap-3 px-page py-3">
        <Link
          href={`/dashboard/${designer.username}`}
          aria-label={t("{displayName}’s profile", {
            displayName: designer.display_name,
          })}
          className="rounded-pill"
        >
          <Avatar
            size={56}
            ring="gradient"
            name={designer.display_name}
            src={designer.avatar_url}
          />
        </Link>
        <div className="min-w-0 flex-1">
          <Link
            href={`/dashboard/${designer.username}`}
            className="block truncate text-body-lg font-semibold hover:underline"
          >
            {designer.display_name}
          </Link>
          <p className="truncate text-caption text-text-2">
            {sponsored
              ? t("Sponsored · Made to Measure")
              : t("Made to Measure")}
          </p>
        </div>
      </header>

      <div
        ref={mediaRef}
        data-testid="reel-card-media"
        className="relative aspect-[4/5] w-full overflow-hidden bg-border/30"
      >
        {useVideo && manifest && !clipFailed ? (
          <HlsVideo
            videoRef={videoRef}
            manifest={manifest}
            poster={poster || undefined}
            muted={muted}
            loop
            playsInline
            preload="metadata"
            aria-label={reel.caption || t("Reel")}
            onFail={() => setClipFailed(true)}
            className="absolute inset-0 size-full object-cover"
          />
        ) : poster ? (
          <Image
            src={poster}
            alt={reel.caption || t("Reel")}
            fill
            sizes="(min-width: 744px) 630px, 100vw"
            className="object-cover"
          />
        ) : null}
        {clipFailed ? (
          <Pressable
            type="button"
            onClick={() => setClipFailed(false)}
            className="absolute inset-0 grid place-items-center bg-immersive/50 text-body font-semibold text-on-media"
          >
            {t("Tap to retry")}
          </Pressable>
        ) : null}
        {sponsored ? (
          <span className="absolute start-3 top-1/2 inline-flex h-7 items-center gap-1.5 rounded-pill bg-media-pill px-3 text-micro font-semibold text-on-media">
            <Megaphone size={12} />

            {t("Sponsored")}
          </span>
        ) : null}
        <Pressable
          type="button"
          aria-label={muted ? t("Sound off") : t("Sound on")}
          aria-pressed={!muted}
          onClick={() => setMuted((m) => !m)}
          className="absolute bottom-3 end-3 grid size-11 place-items-center rounded-pill text-on-media transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none after:absolute after:size-8 after:rounded-pill after:bg-media-pill after:transition-colors hover:after:bg-immersive/80"
        >
          <span className="relative z-10">
            {muted ? <VolumeX size={16} /> : <Volume2 size={16} />}
          </span>
        </Pressable>
      </div>

      <div className="flex items-center gap-3 px-page pt-1">
        <CountButton
          label={reel.liked ? t("Unlike") : t("Like")}
          pressed={reel.liked}
          count={reel.like_count}
          onClick={onLike}
        >
          <Heart
            size={24}
            filled={reel.liked}
            className={clsx(reel.liked && "text-like")}
          />
        </CountButton>
        <CountButton
          label={t("Comment")}
          count={reel.comment_count}
          onClick={onComment}
        >
          <MessageCircle size={24} />
        </CountButton>
        {sponsored ? null : (
          <CountButton
            label={reel.reposted ? t("Remove repost") : t("Repost")}
            pressed={reel.reposted}
            count={reel.repost_count}
            onClick={onRepost}
          >
            <Repeat2
              size={24}
              className={clsx(reel.reposted && "text-accent-text")}
            />
          </CountButton>
        )}
        <CountButton
          label={t("Share")}
          count={reel.share_count ?? 0}
          onClick={onShare}
        >
          <Send size={24} />
        </CountButton>
        <span className="flex-1" />
        <Pressable
          type="button"
          aria-label={reel.saved ? t("Remove from saved") : t("Save")}
          aria-pressed={reel.saved}
          onClick={onSave}
          className="grid size-11 place-items-center rounded-pill text-text transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none"
        >
          <HangerIcon size={24} filled={reel.saved} />
        </Pressable>
      </div>

      <div className="px-page pb-4">
        {price ? <p className="text-title font-semibold">{price}</p> : null}
        {reel.caption ? (
          <p className="mt-1 text-body-lg">
            {expanded ? reel.caption : caption.head}
            {caption.truncated && !expanded ? (
              <>
                …{" "}
                <Pressable
                  type="button"
                  onClick={() => setExpanded(true)}
                  className="text-text-2 hover:underline"
                >
                  {t("more")}
                </Pressable>
              </>
            ) : null}
          </p>
        ) : null}
      </div>
    </article>
  );
}
