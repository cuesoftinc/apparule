"use client";

// The dark room of a live (LV2 and LV4): a card centred on the immersive
// ground (the whole screen on a phone) with the host's still or video, the
// header, the chat and a bottom bar. Both themes draw the same. From 744 the
// picture fills the card under the header and chat fades, and the chat and
// bar sit on the card's foot, as on a phone.
import { Pressable } from "@/components/ui/Pressable";
import { RoleBadges } from "@/components/ui/VerifiedBadge";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import Image from "next/image";
import { Ban, Flag, MicOff, Radio } from "@/components/icons";
import { useEffect, useRef, useState, type ReactNode } from "react";
import type { LiveComment } from "@/models/entities/live";
import { HlsVideo } from "@/components/media/HlsVideo";
import { useHlsSupported } from "@/components/media/use-hls";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

/** Full-screen dialog on the immersive ground; Escape and `onClose` leave. */
export function RoomDialog({
  label,
  onClose,
  children,
}: {
  label: string;
  onClose: () => void;
  children: ReactNode;
}) {
  return (
    <RadixDialog.Root
      open
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
    >
      <RadixDialog.Portal>
        <RadixDialog.Content
          aria-describedby={undefined}
          onOpenAutoFocus={(e) => {
            e.preventDefault();
            (e.currentTarget as HTMLElement).focus();
          }}
          data-testid="live-room"
          className="fixed inset-0 z-40 flex items-center justify-center bg-immersive text-on-media outline-none"
        >
          <RadixDialog.Title className="sr-only">{label}</RadixDialog.Title>
          {children}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

/** The card: 462 px wide and the screen minus 80 px tall; a phone fills the screen. */
export function RoomCard({
  children,
  className,
  loading = false,
}: {
  children: ReactNode;
  className?: string;
  /** The card has no fill while the room connects. */
  loading?: boolean;
}) {
  return (
    <div
      data-testid="live-card"
      className={clsx(
        "relative isolate overflow-hidden",
        loading ? "bg-immersive" : "bg-immersive-card",
        "max-md:h-dvh max-md:w-full",
        "md:h-[calc(100dvh-80px)] md:w-[462px] md:rounded-3xl",
        className,
      )}
    >
      {children}
    </div>
  );
}

/** The still, or the video where the browser plays HLS, faded into the card at both ends. */
export function RoomMedia({
  poster,
  manifest,
  unavailable = false,
  dim,
  muted = true,
  children,
}: {
  poster: string | null;
  manifest?: string;
  /** A test stream: no player, a plain notice over the still. */
  unavailable?: boolean;
  dim?: boolean;
  muted?: boolean;
  /** Drawn over the still: the host's camera. */
  children?: ReactNode;
}) {
  const t = useT();
  const supported = useHlsSupported();
  const [failed, setFailed] = useState(false);
  return (
    <>
      <div className="absolute inset-x-0 top-[72px] bottom-[210px] md:inset-y-0">
        {manifest && supported && !failed && !unavailable ? (
          <HlsVideo
            manifest={manifest}
            onFail={() => setFailed(true)}
            poster={poster ?? undefined}
            autoPlay
            playsInline
            muted={muted}
            className="size-full object-cover"
          />
        ) : poster ? (
          <Image
            src={poster}
            alt=""
            fill
            priority
            sizes="(max-width: 743px) 100vw, 462px"
            className="object-cover"
          />
        ) : null}
        {unavailable ? (
          <p
            role="status"
            data-testid="preview-unavailable"
            className="absolute inset-x-6 top-1/2 z-10 -translate-y-1/2 text-center text-body text-on-media-soft"
          >
            {t("Preview unavailable on test streams")}
          </p>
        ) : null}
        {children}
      </div>
      <div
        aria-hidden
        className="absolute inset-x-0 top-0 h-[150px] bg-gradient-to-b from-immersive-card from-45% to-transparent"
      />
      <div
        aria-hidden
        className="absolute inset-x-0 bottom-0 h-[330px] bg-gradient-to-t from-immersive-card from-35% via-immersive-card/70 to-transparent md:h-[460px] md:from-0% md:via-immersive-card/85 md:via-45%"
      />
      {dim ? (
        <div aria-hidden className="absolute inset-0 bg-immersive/60" />
      ) : null}
    </>
  );
}

/** A bar at the top of the card: "Connecting to the live…", "Reconnecting". */
export function RoomBanner({ children }: { children: ReactNode }) {
  return (
    <div
      role="status"
      data-testid="room-banner"
      className="absolute inset-x-4 top-[88px] z-20 flex h-10 items-center gap-2 rounded-xl bg-immersive-card/95 px-3 text-caption text-on-media"
    >
      <Radio size={16} className="shrink-0" aria-hidden />
      {children}
    </div>
  );
}

const ROW_ACTION =
  "grid size-8 shrink-0 cursor-pointer place-items-center rounded-pill text-on-media-soft opacity-0 transition-[opacity,background-color] duration-120 ease-standard hover:bg-scrim/40 hover:text-on-media focus-visible:opacity-100 active:bg-scrim/60 group-hover:opacity-100 motion-reduce:transition-none [@media(pointer:coarse)]:opacity-100";

/** The chat as the last few lines over the media, newest at the bottom. */
export function RoomComments({
  comments,
  hostUsername,
  onReport,
  onHide,
  onMute,
  className,
}: {
  comments: LiveComment[];
  hostUsername: string;
  /** Reports a line; the host's own and the viewer's own carry none. */
  onReport?: (comment: LiveComment) => (() => void) | undefined;
  /** The host's controls: hide a line, mute its author. */
  onHide?: (comment: LiveComment) => void;
  onMute?: (comment: LiveComment) => void;
  className?: string;
}) {
  const t = useT();
  const ref = useRef<HTMLUListElement>(null);
  useEffect(() => {
    if (ref.current) ref.current.scrollTop = ref.current.scrollHeight;
  }, [comments.length]);
  return (
    <ul
      ref={ref}
      aria-label={t("Live chat")}
      aria-live="polite"
      data-testid="live-comments"
      className={clsx(
        "absolute inset-x-4 z-10 flex max-h-[190px] flex-col gap-3 overflow-y-auto md:end-auto md:w-[284px] md:[text-shadow:0_1px_2px_rgb(0_0_0/0.45)] [scrollbar-width:none]",
        className,
      )}
    >
      {comments.slice(-6).map((c) => {
        const own = c.author.username === hostUsername;
        const report = own ? undefined : onReport?.(c);
        const moderated = !own && Boolean(onHide || onMute);
        return (
          <li key={c.id} className="group flex items-start gap-3">
            <span className="relative mt-0.5 size-6 shrink-0 overflow-hidden rounded-pill bg-border">
              {c.author.avatar_url ? (
                <Image
                  src={c.author.avatar_url}
                  alt=""
                  fill
                  sizes="24px"
                  className="object-cover"
                />
              ) : null}
            </span>
            <div className="min-w-0 text-caption">
              <p className="flex items-center gap-2 font-display font-medium text-on-media">
                {c.author.display_name}
                <RoleBadges person={c.author} />
                {c.author.username === hostUsername ? (
                  <span className="rounded-pill bg-accent px-2 text-micro font-semibold text-on-accent">
                    {t("Host")}
                  </span>
                ) : null}
              </p>
              <p className="text-body text-on-media">{c.body}</p>
            </div>
            {report ? (
              <Pressable
                type="button"
                aria-label={t("Report {displayName}'s comment", {
                  displayName: c.author.display_name,
                })}
                onClick={report}
                className={clsx("ms-auto", ROW_ACTION)}
              >
                <Flag size={14} aria-hidden />
              </Pressable>
            ) : null}
            {moderated ? (
              <span className="ms-auto flex shrink-0 gap-1">
                <Pressable
                  type="button"
                  aria-label={t("Hide {name}’s comment", {
                    name: c.author.display_name,
                  })}
                  onClick={() => onHide?.(c)}
                  className={ROW_ACTION}
                >
                  <Ban size={14} aria-hidden />
                </Pressable>
                <Pressable
                  type="button"
                  aria-label={t("Mute {name}", { name: c.author.display_name })}
                  onClick={() => onMute?.(c)}
                  className={ROW_ACTION}
                >
                  <MicOff size={14} aria-hidden />
                </Pressable>
              </span>
            ) : null}
          </li>
        );
      })}
    </ul>
  );
}

export const REACTIONS = [
  { kind: "heart", glyph: "\u{1F49C}", label: N_("Send a heart") },
  { kind: "applause", glyph: "\u{1F44F}", label: N_("Send applause") },
  { kind: "fire", glyph: "\u{1F525}", label: N_("Send fire") },
] as const;

export function useHearts() {
  const [bursts, setBursts] = useState<number[]>([]);
  return {
    bursts,
    add: () => {
      const id = Date.now() + Math.random();
      setBursts((b) => [...b.slice(-6), id]);
      setTimeout(() => setBursts((b) => b.filter((x) => x !== id)), 1300);
    },
  };
}

/** The host's camera: shows the stream the hook opened. */
export function CameraVideo({
  stream,
  className,
}: {
  stream: MediaStream | null;
  className?: string;
}) {
  const t = useT();
  const ref = useRef<HTMLVideoElement>(null);
  useEffect(() => {
    if (ref.current) ref.current.srcObject = stream;
  }, [stream]);
  return (
    <video
      ref={ref}
      autoPlay
      playsInline
      muted
      aria-label={t("Your camera")}
      className={className}
    />
  );
}
