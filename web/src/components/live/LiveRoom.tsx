"use client";

// The dark room of a live (LV2 and LV4): a card centred on the immersive
// ground (the whole screen on a phone) with the host's still or video, the
// header, the chat and a bottom bar. Both themes draw the same. From 744 the
// card keeps its 9:16 and the chat docks in a pane of its own: beside the card
// from 880, stacked under it below that.
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import Image from "next/image";
import { Flag, Radio } from "lucide-react";
import { useEffect, useRef, useState, type ReactNode } from "react";
import type { LiveComment } from "@/models/entities/live";
import { useNativeHls } from "@/components/reels/use-media-query";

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
          className="fixed inset-0 z-40 flex items-center justify-center overflow-y-auto bg-immersive text-on-media outline-none md:[--card-h:min(calc(100dvh-80px),calc((100vw-104px)*16/9))]"
        >
          <RadixDialog.Title className="sr-only">{label}</RadixDialog.Title>
          {children}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

/**
 * The card: 9:16, the screen minus 80 px tall (462 wide at 900 high) and
 * never wider than the room left of the window; a phone fills the screen.
 */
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
        "md:h-[var(--card-h)] md:w-[calc(var(--card-h)*0.5625)] md:rounded-3xl",
        className,
      )}
    >
      {children}
    </div>
  );
}

/**
 * The card and its chat. A phone has no pane: the chat overlays the card as
 * before. From 744 the card is 9:16 and the chat docks in a pane the card's
 * height: beside it from 880, a short pane under it below that.
 */
export function RoomStage({
  card,
  chat,
}: {
  card: ReactNode;
  chat: ReactNode;
}) {
  return (
    <div
      data-testid="live-stage"
      className={clsx(
        "max-md:contents md:flex md:flex-col md:items-center md:gap-4",
        "md:[--card-h:max(320px,min(calc(100dvh-80px-248px),calc((100vw-104px)*16/9)))]",
        "min-[880px]:flex-row min-[880px]:gap-6",
        "min-[880px]:[--card-h:min(calc(100dvh-80px),calc((100vw-104px-344px)*16/9))]",
      )}
    >
      {card}
      {chat ? (
        <div
          data-testid="live-chat-pane"
          className={clsx(
            "max-md:pointer-events-none max-md:absolute max-md:inset-0",
            "md:relative md:flex md:h-[232px] md:w-[calc(var(--card-h)*0.5625)] md:flex-col md:gap-3 md:rounded-3xl md:bg-immersive-card md:p-4",
            "min-[880px]:h-[var(--card-h)] min-[880px]:w-[320px]",
          )}
        >
          {chat}
        </div>
      ) : null}
    </div>
  );
}

/** The still, or the video where the browser plays HLS, faded into the card at both ends. */
export function RoomMedia({
  poster,
  manifest,
  dim,
  muted = true,
  children,
}: {
  poster: string | null;
  manifest?: string;
  dim?: boolean;
  muted?: boolean;
  /** Drawn over the still: the host's camera. */
  children?: ReactNode;
}) {
  const native = useNativeHls();
  return (
    <>
      <div className="absolute inset-x-0 top-[72px] bottom-[210px] md:inset-y-0">
        {manifest && native ? (
          <video
            src={manifest}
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
            sizes="(max-width: 743px) 100vw, 640px"
            className="object-cover"
          />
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

/** The chat as the last few lines over the media, newest at the bottom. */
export function RoomComments({
  comments,
  hostUsername,
  onReport,
  className,
}: {
  comments: LiveComment[];
  hostUsername: string;
  /** Reports a line; the host's own and the viewer's own carry none. */
  onReport?: (comment: LiveComment) => (() => void) | undefined;
  className?: string;
}) {
  const ref = useRef<HTMLUListElement>(null);
  useEffect(() => {
    if (ref.current) ref.current.scrollTop = ref.current.scrollHeight;
  }, [comments.length]);
  return (
    <ul
      ref={ref}
      aria-label="Live chat"
      aria-live="polite"
      data-testid="live-comments"
      className={clsx(
        "flex flex-col gap-3 overflow-y-auto [scrollbar-width:none] max-md:pointer-events-auto max-md:absolute max-md:inset-x-4 max-md:z-10 max-md:max-h-[190px] md:min-h-0 md:flex-1",
        className,
      )}
    >
      {comments.slice(-20).map((c) => {
        const report =
          c.author.username === hostUsername ? undefined : onReport?.(c);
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
                {c.author.username === hostUsername ? (
                  <span className="rounded-pill bg-accent px-2 text-micro font-semibold text-on-accent">
                    Host
                  </span>
                ) : null}
              </p>
              <p className="text-body text-on-media">{c.body}</p>
            </div>
            {report ? (
              <button
                type="button"
                aria-label={`Report ${c.author.display_name}'s comment`}
                onClick={report}
                className="ml-auto grid size-8 shrink-0 cursor-pointer place-items-center rounded-pill text-on-media-soft opacity-0 transition-[opacity,background-color] duration-120 ease-standard hover:bg-scrim/40 hover:text-on-media focus-visible:opacity-100 active:bg-scrim/60 group-hover:opacity-100 motion-reduce:transition-none [@media(pointer:coarse)]:opacity-100"
              >
                <Flag size={14} aria-hidden />
              </button>
            ) : null}
          </li>
        );
      })}
    </ul>
  );
}

export const REACTIONS = [
  { kind: "heart", glyph: "\u{1F49C}", label: "Send a heart" },
  { kind: "applause", glyph: "\u{1F44F}", label: "Send applause" },
  { kind: "fire", glyph: "\u{1F525}", label: "Send fire" },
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
      aria-label="Your camera"
      className={className}
    />
  );
}
