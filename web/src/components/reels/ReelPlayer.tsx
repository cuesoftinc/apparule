"use client";

// ReelPlayer — the Reels stage (Figma `Reel Player` 1080:20768): poster or
// HLS video on the immersive ground, top and bottom scrims, header tabs,
// Sound Toggle, Look Info (look tag, author, caption, audio) and the Video
// Track. Tap toggles sound, double-tap likes (SI-2, MI-1); the track fills as
// it plays. Reduced motion shows a Play button instead of autoplaying.
import { Pressable } from "@/components/ui/Pressable";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type ReactNode,
  type TouchEvent,
} from "react";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import {
  ChevronRight,
  Heart,
  NotepadText,
  Pause,
  Play,
  Plus,
  RotateCw,
  Shirt,
  SlidersHorizontal,
  Volume2,
  VolumeX,
} from "lucide-react";
import { useShellChrome } from "@/components/dashboard/shell-chrome";
import { Avatar } from "@/components/ui/Avatar";
import { formatMoney } from "@/lib/format";
import type { Reel, ReelsTab } from "@/models/entities/reel";
import styles from "./reels.module.css";
import { useNativeHls, usePrefersReducedMotion } from "./use-media-query";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const TABS: { key: ReelsTab; label: string }[] = [
  { key: "reels", label: N_("Reels") },
  { key: "following", label: N_("Following") },
];

const CAPTION_LIMIT = 52;
const TICK_MS = 250;
const SWIPE_PX = 60;

export function lookLabel(reel: Reel): string | null {
  if (!reel.price) return null;
  const price = formatMoney(reel.price.amount_minor, reel.price.currency);
  return `${reel.look_title ?? "Request this look"} · ${price}`;
}

export function truncateCaption(text: string): {
  head: string;
  truncated: boolean;
} {
  if (text.length <= CAPTION_LIMIT) return { head: text, truncated: false };
  const cut = text.slice(0, CAPTION_LIMIT);
  const space = cut.lastIndexOf(" ");
  const head = (space > 24 ? cut.slice(0, space) : cut).replace(
    /[\s,;:.\-–]+$/,
    "",
  );
  return { head, truncated: true };
}

export interface ReelHeaderProps {
  tab: ReelsTab;
  onTab: (tab: ReelsTab) => void;
  /** Phone width only: the plus that opens Create (the rail carries it above). */
  showCreate: boolean;
}

export function ReelHeader({ tab, onTab, showCreate }: ReelHeaderProps) {
  const t = useT();
  const { openCreate } = useShellChrome();
  const tabRefs = useRef<(HTMLButtonElement | null)[]>([]);
  const onTabKey = (e: KeyboardEvent<HTMLDivElement>) => {
    if (e.key !== "ArrowLeft" && e.key !== "ArrowRight") return;
    e.preventDefault();
    const at = TABS.findIndex((t) => t.key === tab);
    const step = e.key === "ArrowRight" ? 1 : -1;
    const next = (at + step + TABS.length) % TABS.length;
    onTab(TABS[next]!.key);
    tabRefs.current[next]?.focus();
  };
  return (
    <header className="absolute inset-x-0 top-3 z-10 flex h-11 items-center justify-between px-2.5 text-on-media">
      <div className="flex w-11 justify-start">
        {showCreate ? (
          <Pressable
            type="button"
            aria-label={t("Create")}
            aria-haspopup="menu"
            onClick={(event) => openCreate(event.currentTarget)}
            className="grid size-11 place-items-center rounded-pill transition-colors duration-120 ease-standard hover:bg-white/15 active:bg-white/25"
          >
            <Plus size={24} />
          </Pressable>
        ) : null}
      </div>
      <div
        role="tablist"
        aria-label={t("Reels")}
        onKeyDown={onTabKey}
        className="flex items-center gap-3"
      >
        {TABS.map((t, i) => {
          const active = t.key === tab;
          return (
            <Pressable
              key={t.key}
              ref={(el) => {
                tabRefs.current[i] = el;
              }}
              type="button"
              role="tab"
              aria-selected={active}
              tabIndex={active ? 0 : -1}
              onClick={() => onTab(t.key)}
              className={clsx(
                "relative h-11 px-1 text-body-lg font-medium transition-colors duration-120 ease-standard",
                "hover:text-on-media active:opacity-80",
                active ? "text-on-media" : "text-on-media-soft",
              )}
            >
              {t.label}
              {active ? (
                <span
                  aria-hidden="true"
                  className="absolute bottom-1.5 start-1/2 h-0.5 w-6 -translate-x-1/2 rounded-pill bg-accent"
                />
              ) : null}
            </Pressable>
          );
        })}
      </div>
      <div className="flex w-11 justify-end">
        <Pressable
          type="button"
          aria-label={t("Filter Reels")}
          className="grid size-11 place-items-center rounded-pill transition-colors duration-120 ease-standard hover:bg-white/15 active:bg-white/25"
        >
          <SlidersHorizontal size={22} />
        </Pressable>
      </div>
    </header>
  );
}

export interface ReelPlayerProps {
  reel: Reel;
  muted: boolean;
  onToggleMuted: () => void;
  onLike: () => void;
  onFollow: () => void;
  onWatched: (ms: number) => void;
  /** Called with the vertical swipe direction on touch. */
  onSwipe: (delta: 1 | -1) => void;
  /** `next` or `prev` picks the entrance animation of a snap (SI-2). */
  direction: "next" | "prev" | null;
  header: ReactNode;
  /** The phone puts the Action Rail inside the stage. */
  rail?: ReactNode;
  /** Bottom notice (repost toast, error toasts). */
  notice?: ReactNode;
}

export function ReelPlayer({
  reel,
  muted,
  onToggleMuted,
  onLike,
  onFollow,
  onWatched,
  onSwipe,
  direction,
  header,
  rail,
  notice,
}: ReelPlayerProps) {
  const t = useT();
  const reduced = usePrefersReducedMotion();
  const videoRef = useRef<HTMLVideoElement>(null);
  const [expanded, setExpanded] = useState(false);
  // null follows the system: autoplay unless motion is reduced.
  const [manual, setManual] = useState<boolean | null>(null);
  const [progress, setProgress] = useState(0);
  const progressRef = useRef(0);
  const watchedRef = useRef(onWatched);
  useEffect(() => {
    watchedRef.current = onWatched;
  });
  const [burst, setBurst] = useState(0);
  const [playError, setPlayError] = useState(false);
  const tapTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const touchY = useRef<{ x: number; y: number } | null>(null);

  const manifest =
    reel.playback.state === "ready" ? reel.playback.manifest_url : undefined;
  const failed = reel.playback.state === "failed" || playError;
  const processing = reel.playback.state === "processing";
  const poster = reel.playback.poster_url ?? "";
  const wantsPlay = manual ?? !reduced;
  const playing = wantsPlay && !failed && !processing;

  const native = useNativeHls();
  const useVideo = Boolean(manifest) && native;

  useEffect(() => {
    const el = videoRef.current;
    if (!el || !useVideo) return;
    el.muted = muted;
    if (playing) void el.play().catch(() => undefined);
    else el.pause();
  }, [useVideo, muted, playing]);

  // Poster stand-in: the track advances on a timer while "playing".
  useEffect(() => {
    if (useVideo || !playing) return;
    const timer = setInterval(() => {
      const next =
        progressRef.current + TICK_MS / Math.max(reel.duration_ms, 1000);
      watchedRef.current(Math.min(next, 1) * reel.duration_ms);
      progressRef.current = next >= 1 ? 0 : next;
      setProgress(progressRef.current);
    }, TICK_MS);
    return () => clearInterval(timer);
  }, [useVideo, playing, reel.duration_ms]);

  useEffect(() => {
    return () => {
      if (tapTimer.current) clearTimeout(tapTimer.current);
    };
  }, []);

  const handleTap = useCallback(() => {
    if (tapTimer.current) clearTimeout(tapTimer.current);
    tapTimer.current = setTimeout(onToggleMuted, 220);
  }, [onToggleMuted]);

  const handleDoubleTap = useCallback(() => {
    if (tapTimer.current) clearTimeout(tapTimer.current);
    if (!reel.liked) onLike();
    setBurst((b) => b + 1);
  }, [reel.liked, onLike]);

  const onTouchStart = (e: TouchEvent) => {
    const t = e.touches[0];
    touchY.current = t ? { x: t.clientX, y: t.clientY } : null;
  };
  const onTouchEnd = (e: TouchEvent) => {
    const start = touchY.current;
    const t = e.changedTouches[0];
    touchY.current = null;
    if (!start || !t) return;
    const dy = t.clientY - start.y;
    const dx = t.clientX - start.x;
    if (Math.abs(dy) > SWIPE_PX && Math.abs(dy) > Math.abs(dx)) {
      onSwipe(dy < 0 ? 1 : -1);
    }
  };

  const label = lookLabel(reel);
  const caption = truncateCaption(reel.caption ?? "");
  const designer = reel.designer;

  const soundToggle = (
    <Pressable
      type="button"
      aria-label={muted ? t("Sound off") : t("Sound on")}
      aria-pressed={!muted}
      onClick={onToggleMuted}
      className={clsx(
        "grid size-11 place-items-center rounded-pill text-on-media",
        rail ? "relative" : "absolute end-1 top-[40%]",
        "transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none",
        "after:absolute after:size-8 after:rounded-pill after:bg-media-pill after:transition-colors after:duration-150 hover:after:bg-immersive/80",
      )}
    >
      <span className="relative z-10">
        {muted ? <VolumeX size={16} /> : <Volume2 size={16} />}
      </span>
    </Pressable>
  );

  return (
    <div
      data-testid="reel-player"
      data-playing={playing || undefined}
      className="relative size-full overflow-hidden rounded-[16px] bg-immersive text-on-media max-md:rounded-none"
    >
      <div
        key={reel.id}
        className={clsx(
          "absolute inset-0",
          direction === "next" && styles.slideNext,
          direction === "prev" && styles.slidePrev,
        )}
      >
        {/* The tap surface is a pointer gesture zone: Sound Toggle is the
            keyboard path to the same action. */}
        <div
          data-testid="reel-surface"
          className="absolute inset-0 select-none"
          onClick={handleTap}
          onDoubleClick={handleDoubleTap}
          onTouchStart={onTouchStart}
          onTouchEnd={onTouchEnd}
        >
          {useVideo ? (
            <video
              ref={videoRef}
              src={manifest}
              poster={poster || undefined}
              loop
              muted={muted}
              playsInline
              preload="auto"
              aria-label={reel.caption || t("Reel")}
              onTimeUpdate={(e) => {
                const el = e.currentTarget;
                if (el.duration > 0) setProgress(el.currentTime / el.duration);
                onWatched(el.currentTime * 1000);
              }}
              onError={() => setPlayError(true)}
              className="absolute inset-0 size-full object-cover"
            />
          ) : poster ? (
            <Image
              src={poster}
              alt={reel.caption || t("Reel")}
              fill
              priority
              sizes="(min-width: 744px) 480px, 100vw"
              className="object-cover"
            />
          ) : null}
        </div>
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 top-0 h-40 bg-linear-to-b from-immersive/90 via-immersive/40 to-transparent"
        />
        <div
          aria-hidden="true"
          className="pointer-events-none absolute inset-x-0 bottom-0 h-[560px] max-h-[66%] bg-linear-to-t from-immersive/90 via-immersive/45 to-transparent"
        />

        {burst > 0 ? (
          <span
            key={burst}
            aria-hidden="true"
            className={clsx(
              "pointer-events-none absolute inset-0 grid place-items-center",
              styles.heart,
            )}
          >
            <Heart size={96} className="fill-white text-white drop-shadow-lg" />
          </span>
        ) : null}

        {reduced && !failed && !processing ? (
          <Pressable
            type="button"
            aria-label={playing ? t("Pause") : t("Play")}
            onClick={() => setManual(!playing)}
            className={clsx(
              "absolute start-1/2 top-[38%] grid size-16 -translate-x-1/2 place-items-center rounded-pill bg-media-pill text-on-media",
              "transition-transform duration-120 ease-standard hover:scale-105 active:scale-95 motion-reduce:transition-none",
              playing && "opacity-60",
            )}
          >
            {playing ? (
              <Pause size={28} className="fill-current" />
            ) : (
              <Play size={28} className="fill-current" />
            )}
          </Pressable>
        ) : null}

        {failed ? (
          <div className="absolute inset-x-0 top-[38%] flex flex-col items-center gap-3 px-8 text-center">
            <p className="text-body-lg font-semibold">
              {t("Couldn’t play this video")}
            </p>
            <Pressable
              type="button"
              onClick={() => setPlayError(false)}
              className="inline-flex h-9 items-center gap-2 rounded-pill bg-media-pill px-4 text-caption font-semibold transition-colors duration-120 ease-standard hover:bg-white/25 active:bg-white/35"
            >
              <RotateCw size={14} />

              {t("Retry")}
            </Pressable>
          </div>
        ) : null}
        {processing ? (
          <p className="absolute inset-x-0 top-[38%] px-8 text-center text-body font-medium text-on-media-soft">
            {t("This Reel is still processing")}
          </p>
        ) : null}
      </div>

      {header}

      {rail ? (
        // The Sound Toggle rides above the rail, so it can never sit over a
        // count at any width or height.
        <div
          data-testid="reel-rail"
          className="absolute bottom-[112px] end-2 flex flex-col items-center gap-3"
        >
          {soundToggle}
          {rail}
        </div>
      ) : (
        soundToggle
      )}

      <div className="absolute inset-x-0 bottom-[112px] max-w-[332px] pe-3 max-md:max-w-[300px]">
        {reel.reposted_by ? (
          <p className="mb-1 flex items-center gap-1.5 px-4 text-caption text-on-media-soft">
            {t("Reposted by")} {reel.reposted_by.account.display_name}
          </p>
        ) : null}
        {label ? (
          <div className="px-4">
            <Link
              href={`/p/${reel.id}`}
              className="inline-flex h-8 items-center gap-2 rounded-pill bg-media-pill px-3 text-caption font-semibold text-on-media transition-colors duration-120 ease-standard hover:bg-immersive/90 active:bg-immersive"
            >
              <Shirt size={16} />
              {label}
              <ChevronRight size={14} />
            </Link>
          </div>
        ) : null}
        <div className="mt-2 flex items-center gap-2 px-3">
          <Link
            href={`/dashboard/${designer.username}`}
            aria-label={t("{displayName}’s profile", {
              displayName: designer.display_name,
            })}
            className="rounded-pill"
          >
            <Avatar
              size={32}
              ring="gradient"
              name={designer.display_name}
              src={designer.avatar_url}
            />
          </Link>
          <Link
            href={`/dashboard/${designer.username}`}
            className="max-w-[140px] truncate text-body font-semibold hover:underline"
          >
            {designer.display_name}
          </Link>
          <Pressable
            type="button"
            aria-pressed={Boolean(designer.viewer_follows)}
            onClick={onFollow}
            className={clsx(
              "inline-flex h-7 items-center rounded-pill border px-3.5 text-caption font-medium",
              "transition-colors duration-120 ease-standard active:scale-95 motion-reduce:active:scale-100",
              designer.viewer_follows
                ? "border-transparent bg-white/20 hover:bg-white/30"
                : "border-on-media-soft hover:bg-white/15 active:bg-white/25",
            )}
          >
            {designer.viewer_follows ? t("Following") : t("Follow")}
          </Pressable>
        </div>
        {reel.caption ? (
          <p className="mt-2 px-4 text-body leading-[21px]">
            {expanded ? reel.caption : caption.head}
            {caption.truncated && !expanded ? (
              <>
                …{" "}
                <Pressable
                  type="button"
                  onClick={() => setExpanded(true)}
                  className="font-medium hover:underline"
                >
                  {t("more")}
                </Pressable>
              </>
            ) : null}
          </p>
        ) : null}
        <p className="mt-1.5 flex items-center gap-2 px-4 text-micro text-on-media-soft">
          <NotepadText size={14} aria-hidden="true" />
          <span className="truncate">
            {t("Original audio ·")} {designer.display_name}
          </span>
        </p>
      </div>

      <div
        role="progressbar"
        aria-label={t("Playback position")}
        aria-valuemin={0}
        aria-valuemax={100}
        aria-valuenow={Math.round(progress * 100)}
        className="absolute inset-x-4 bottom-[102px] h-0.5 rounded-pill bg-media-track"
      >
        <div
          data-testid="reel-progress"
          className="h-full rounded-pill bg-on-media"
          style={{
            width: `${progress * 100}%`,
            transition: reduced ? "none" : `width ${TICK_MS}ms linear`,
          }}
        />
      </div>

      {notice ? (
        <div className="pointer-events-none absolute inset-x-4 bottom-4 flex justify-center max-md:bottom-[110px]">
          {notice}
        </div>
      ) : null}
    </div>
  );
}
