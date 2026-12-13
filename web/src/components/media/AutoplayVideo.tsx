"use client";

// AutoplayVideo — a feed video, as Instagram plays one: muted and looping
// once half of it shows, only the most visible one at a time, paused when it
// scrolls away or the tab is hidden. The poster stands until the first frame
// (no spinner); the player is mounted only near the viewport, so a long feed
// holds a handful of players. Under the browser's data-saver setting or
// reduced motion it stays a poster with a play button.
import { useEffect, useId, useRef, useState } from "react";
import Image from "next/image";
import { Pressable } from "@/components/ui/Pressable";
import { Play, Volume2, VolumeX } from "@/components/icons";
import { usePrefersReducedMotion } from "@/components/reels/use-media-query";
import { useT } from "@/i18n/I18nProvider";
import { HlsVideo } from "./HlsVideo";
import { useHlsSupported } from "./use-hls";
import {
  forgetVisibleRatio,
  reportVisibleRatio,
  useFeedMuted,
  useIsWinner,
  useReducedData,
} from "./feed-video-state";

export interface AutoplayVideoProps {
  manifest: string;
  poster?: string;
  label: string;
  sizes?: string;
}

export function AutoplayVideo({
  manifest,
  poster,
  label,
  sizes,
}: AutoplayVideoProps) {
  const t = useT();
  const id = useId();
  const rootRef = useRef<HTMLDivElement>(null);
  const videoRef = useRef<HTMLVideoElement>(null);
  const [near, setNear] = useState(false);
  const [failed, setFailed] = useState(false);
  const [started, setStarted] = useState(false);
  const [hidden, setHidden] = useState(false);
  const [muted, setMuted] = useFeedMuted();
  const supported = useHlsSupported();
  const reducedMotion = usePrefersReducedMotion();
  const reducedData = useReducedData();
  const winner = useIsWinner(id);

  const holdBack = (reducedMotion || reducedData) && !started;
  const playing = winner && !holdBack && !hidden && !failed;

  // How much shows (to pick the one that plays) and whether it is near
  // enough to mount a player at all.
  useEffect(() => {
    const el = rootRef.current;
    if (!el) return;
    const visible = new IntersectionObserver(
      ([entry]) =>
        reportVisibleRatio(
          id,
          entry?.isIntersecting ? entry.intersectionRatio : 0,
        ),
      { threshold: [0, 0.25, 0.5, 0.75, 1] },
    );
    const nearby = new IntersectionObserver(
      ([entry]) => setNear(Boolean(entry?.isIntersecting)),
      { rootMargin: "50% 0px 100% 0px" },
    );
    visible.observe(el);
    nearby.observe(el);
    return () => {
      visible.disconnect();
      nearby.disconnect();
      forgetVisibleRatio(id);
    };
  }, [id]);

  useEffect(() => {
    const onChange = () => setHidden(document.visibilityState === "hidden");
    onChange();
    document.addEventListener("visibilitychange", onChange);
    return () => document.removeEventListener("visibilitychange", onChange);
  }, []);

  const canPlay = supported && !failed;
  const mounted = canPlay && near && !holdBack;

  useEffect(() => {
    const video = videoRef.current;
    if (!video) return;
    video.muted = muted;
    if (!playing) {
      video.pause();
      return;
    }
    const start = () => void video.play().catch(() => undefined);
    start();
    // A player that was still loading its source when it won starts once it can.
    video.addEventListener("canplay", start);
    return () => video.removeEventListener("canplay", start);
  }, [playing, muted, mounted]);

  return (
    <div ref={rootRef} className="absolute inset-0">
      {poster ? (
        <Image
          src={poster}
          alt={label}
          fill
          sizes={sizes}
          className="object-cover"
        />
      ) : null}
      {mounted ? (
        <HlsVideo
          videoRef={videoRef}
          manifest={manifest}
          muted
          loop
          playsInline
          preload="metadata"
          aria-label={label}
          onFail={() => setFailed(true)}
          className="absolute inset-0 size-full object-cover"
        />
      ) : null}
      {holdBack && canPlay ? (
        <Pressable
          type="button"
          aria-label={t("Play")}
          onClick={(e) => {
            e.stopPropagation();
            setStarted(true);
          }}
          className="absolute inset-0 grid place-items-center"
        >
          <span className="grid size-16 place-items-center rounded-pill bg-media-pill text-on-media">
            <Play size={28} />
          </span>
        </Pressable>
      ) : null}
      {canPlay && !holdBack ? (
        <Pressable
          type="button"
          aria-label={muted ? t("Sound off") : t("Sound on")}
          aria-pressed={!muted}
          onClick={(e) => {
            e.stopPropagation();
            setMuted(!muted);
          }}
          className="absolute bottom-3 end-3 grid size-11 place-items-center rounded-pill text-on-media transition-transform duration-120 ease-standard active:scale-90 motion-reduce:transition-none after:absolute after:size-8 after:rounded-pill after:bg-media-pill after:transition-colors hover:after:bg-immersive/80"
        >
          <span className="relative z-10">
            {muted ? <VolumeX size={16} /> : <Volume2 size={16} />}
          </span>
        </Pressable>
      ) : null}
    </div>
  );
}
