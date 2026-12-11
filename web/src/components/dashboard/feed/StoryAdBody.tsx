"use client";

// A sponsored group in the story viewer: one ad on the same 9:16 card as a
// story, the Sponsored chip from the first frame (it opens Why You See This
// Ad), the ad menu (Why You See This Ad, Hide This Ad, Report Ad), the headline
// and the call to action. It reports one impression after a second on screen
// and a click on the call to action, and moves on after 6 s like a story.
import { Pressable } from "@/components/ui/Pressable";
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { Megaphone, X } from "@/components/icons";
import type { StoryAdServe, StoryStop } from "@/models";
import {
  AD_DWELL_MS,
  reportAdClick,
  reportAdImpression,
} from "@/controllers/use-ad-tracking";
import { StoryRing } from "@/components/ui/StoryRing";
import { useT } from "@/i18n/I18nProvider";
import { AdMenuSheet } from "./AdMenuSheet";
import { IconControl, Segments, SideCard } from "./story-viewer-parts";
import { usePrefersReducedMotion } from "@/components/reels/use-media-query";

const AD_MS = 6000;
const TICK_MS = 50;

export interface StoryAdBodyProps {
  /** The ad group's key (`ad:` and its serve id). */
  username: string;
  accounts: StoryStop[];
  onNavigate: (key: string) => void;
  onClose: () => void;
  /** The look the ad shows opens that post (the feed's post modal). */
  onOpenLook: (postId: string) => void;
  /** The viewer finished the group (its ring turns grey). */
  onAccountSeen: (key: string) => void;
  /** The viewer hid the ad: its ring leaves the tray. */
  onAdHidden?: (serveId: string) => void;
}

function ctaLabel(
  t: ReturnType<typeof useT>,
  cta: StoryAdServe["cta"],
): string {
  if (cta === "request_look") return t("Request This Look");
  if (cta === "view_profile") return t("View Profile");
  return t("Shop the Look");
}

export function StoryAdBody({
  username,
  accounts,
  onNavigate,
  onClose,
  onOpenLook,
  onAccountSeen,
  onAdHidden,
}: StoryAdBodyProps) {
  const t = useT();
  const reduced = usePrefersReducedMotion();
  const position = accounts.findIndex((a) => a.username === username);
  const stop = accounts[position];
  const ad = stop?.ad;
  const prevStop = position > 0 ? accounts[position - 1] : undefined;
  const nextStop =
    position >= 0 && position < accounts.length - 1
      ? accounts[position + 1]
      : undefined;

  const [progress, setProgressState] = useState(0);
  const progressRef = useRef(0);
  const [held, setHeld] = useState(false);
  const [sheet, setSheet] = useState<"menu" | "why" | null>(null);
  const [hidden, setHidden] = useState(false);
  const paused = held || sheet !== null;

  const target = useMemo(
    () =>
      ad
        ? { serveId: ad.serve_id, advertiser: ad.advertiser.display_name }
        : null,
    [ad],
  );

  const go = useCallback(
    (stopTo: StoryStop | undefined) => {
      if (stopTo) onNavigate(stopTo.username);
      else onClose();
    },
    [onNavigate, onClose],
  );
  const next = useCallback(() => {
    onAccountSeen(username);
    go(nextStop);
  }, [onAccountSeen, username, go, nextStop]);
  const prev = useCallback(() => go(prevStop), [go, prevStop]);

  const nextRef = useRef(next);
  useEffect(() => {
    nextRef.current = next;
  }, [next]);

  // One impression after a second on screen, counted once per serve.
  useEffect(() => {
    if (!ad || paused) return;
    const timer = setTimeout(
      () => reportAdImpression(ad.serve_id),
      AD_DWELL_MS,
    );
    return () => clearTimeout(timer);
  }, [ad, paused]);

  // The ad's clock: 6 s, paused while held or a sheet is open.
  useEffect(() => {
    if (paused || hidden) return;
    const timer = setInterval(() => {
      const value = progressRef.current + TICK_MS / AD_MS;
      if (value >= 1) nextRef.current();
      else {
        progressRef.current = value;
        setProgressState(value);
      }
    }, TICK_MS);
    return () => clearInterval(timer);
  }, [paused, hidden]);

  useEffect(() => {
    const onVisibility = () => setHeld(document.hidden);
    document.addEventListener("visibilitychange", onVisibility);
    return () => document.removeEventListener("visibilitychange", onVisibility);
  }, []);

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (sheet !== null) return;
      if (e.key === "ArrowRight") next();
      else if (e.key === "ArrowLeft") prev();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [next, prev, sheet]);

  const touchStart = useRef<number | null>(null);

  if (!ad || !stop) return null;
  const name = ad.advertiser.display_name;
  const profile = `/dashboard/${ad.advertiser.username}`;
  const cta = ctaLabel(t, ad.cta);
  const label = ad.headline ?? name;

  const cardClass = clsx(
    "relative isolate overflow-hidden bg-immersive-card",
    "max-md:fixed max-md:inset-x-0 max-md:top-0 max-md:bottom-16",
    "md:h-[var(--card-h)] md:w-[calc(var(--card-h)*0.5625)] md:rounded-card",
  );
  const ctaClass =
    "flex h-11 max-w-full cursor-pointer items-center gap-2 rounded-pill bg-on-media px-5 text-body font-semibold text-immersive transition-opacity duration-120 ease-standard hover:opacity-90 active:opacity-75 focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none";
  const onCta = () => {
    reportAdClick(ad.serve_id);
    if (ad.post_id && ad.cta !== "view_profile") onOpenLook(ad.post_id);
  };

  return (
    <>
      <SideCard
        url={prevStop?.ad ? (prevStop.ad.media_url ?? null) : null}
        side="left"
        onClick={prev}
      />
      <SideCard
        url={nextStop?.ad ? (nextStop.ad.media_url ?? null) : null}
        side="right"
        onClick={next}
      />
      <div className="flex flex-col items-center max-md:contents">
        <div
          data-testid="story-ad-card"
          className={cardClass}
          onPointerDown={(e) => {
            touchStart.current = e.clientY;
            setHeld(true);
          }}
          onPointerUp={(e) => {
            setHeld(false);
            if (
              e.pointerType === "touch" &&
              touchStart.current !== null &&
              e.clientY - touchStart.current > 120
            ) {
              onClose();
            }
            touchStart.current = null;
          }}
          onPointerCancel={() => setHeld(false)}
        >
          {ad.media_url ? (
            <Image
              src={ad.media_url}
              alt={label}
              fill
              priority
              sizes="(max-width: 743px) 100vw, 420px"
              className="object-cover"
            />
          ) : null}
          <div
            aria-hidden
            className="absolute inset-x-0 top-0 h-28 bg-gradient-to-b from-immersive-card to-transparent"
          />
          <div
            aria-hidden
            className="absolute inset-x-0 bottom-0 h-44 bg-gradient-to-t from-immersive-card via-immersive-card/80 to-transparent"
          />
          <Pressable
            type="button"
            aria-label={t("Previous story")}
            onClick={prev}
            className="absolute inset-y-24 start-0 z-10 w-1/3 cursor-pointer"
          />
          <Pressable
            type="button"
            aria-label={t("Next story")}
            onClick={next}
            className="absolute inset-y-24 end-0 z-10 w-2/3 cursor-pointer"
          />
          <Segments
            count={1}
            current={0}
            progress={progress}
            reduced={reduced}
          />
          <header className="absolute inset-x-4 top-5 z-20 flex items-center gap-3">
            <StoryRing
              kind="unseen"
              size={32}
              name={name}
              src={ad.advertiser.avatar_url}
            />
            <div className="flex min-w-0 flex-1 flex-col items-start">
              <span className="max-w-full truncate font-display text-body font-bold text-on-media">
                {name}
              </span>
              <Pressable
                type="button"
                onClick={() => setSheet("why")}
                className="-ms-1 flex h-6 cursor-pointer items-center gap-1 rounded-pill px-1 text-micro text-on-media-soft transition-colors duration-120 ease-standard hover:bg-on-media/10 hover:text-on-media active:bg-on-media/20 focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none"
              >
                <Megaphone size={12} aria-hidden />
                {t("Sponsored")}
              </Pressable>
            </div>
            <IconControl label={t("Ad")} onClick={() => setSheet("menu")}>
              <svg
                width="24"
                height="24"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
                aria-hidden
              >
                <path d="M5 9h14M11 15h8" />
              </svg>
            </IconControl>
            <IconControl label={t("Close")} onClick={onClose}>
              <X size={24} aria-hidden />
            </IconControl>
          </header>
          <div className="absolute inset-x-4 bottom-4 z-20 flex flex-col items-start gap-4">
            {ad.headline ? (
              <p className="text-body-lg text-on-media md:text-body">
                {ad.headline}
              </p>
            ) : null}
            {ad.post_id && ad.cta !== "view_profile" ? (
              <Pressable type="button" onClick={onCta} className={ctaClass}>
                {cta}
              </Pressable>
            ) : (
              <Link href={profile} onClick={onCta} className={ctaClass}>
                {cta}
              </Link>
            )}
          </div>
        </div>
      </div>
      <AdMenuSheet
        target={sheet ? target : null}
        startAt={sheet === "why" ? "why" : "menu"}
        onOpenChange={(open) => {
          if (!open) setSheet(null);
        }}
        onHidden={(serveId) => {
          setHidden(true);
          onAdHidden?.(serveId);
          go(nextStop);
        }}
      />
    </>
  );
}
