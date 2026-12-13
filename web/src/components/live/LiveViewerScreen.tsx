"use client";

// Live Viewer (LV2, pages.md D-7 `/app/live/{id}`): the room as a dark card
// over the immersive ground. Connecting, live, ended and the reconnecting
// banner are the room; "not live yet", "couldn't load" and "isn't available"
// are pages with the rail.
import { MediaInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  Check,
  ChevronRight,
  Ellipsis,
  Heart,
  Lock,
  Radio,
  Send,
  Shirt,
  X,
} from "@/components/icons";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { useLiveLooks } from "@/controllers/use-live-scale";
import { useAuth } from "@/auth/AuthContext";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { ReportDialog } from "@/components/dashboard/safety/ReportDialog";
import { useToasts } from "@/components/dashboard/toast-context";
import { Avatar } from "@/components/ui/Avatar";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { useLiveViewer } from "@/controllers/use-live";
import { ApiError } from "@/lib/api";
import { formatMoney } from "@/lib/format";
import type { LiveComment, LiveLook, LiveStream } from "@/models/entities/live";
import styles from "./live.module.css";
import { formatClock, formatDay } from "./live-format";
import { ViewerCount } from "./live-parts";
import { LiveBadge } from "@/components/ui/StoryRing";
import { LoadNotice, LiveLookCard, LookRail, TicketGate } from "./LiveScale";
import { PressAccessPanel } from "./PressAccessPanel";
import { StatePage } from "./live-page";
import {
  REACTIONS,
  RoomBanner,
  RoomCard,
  RoomComments,
  RoomDialog,
  RoomMedia,
  useHearts,
} from "./LiveRoom";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

const RUNWAYS = "/dashboard/live";
const BACK = { label: N_("Back to runways"), href: RUNWAYS };

function useLeave() {
  const router = useRouter();
  return () => {
    if (window.history.length > 1) router.back();
    else router.push(RUNWAYS);
  };
}

function HostHeader({
  stream,
  leading,
  onFollow,
  onMore,
  onClose,
}: {
  stream: LiveStream;
  leading: "live" | "replay";
  onFollow: (on: boolean) => void;
  /** Reports the stream; absent for its host. */
  onMore?: () => void;
  onClose: () => void;
}) {
  const t = useT();
  return (
    <header className="absolute inset-x-4 top-5 z-20 flex items-center gap-2">
      <Avatar
        size={32}
        name={stream.host.display_name}
        src={stream.host.avatar_url}
      />
      <div className="min-w-0 flex-1">
        <p className="truncate font-display text-caption font-bold text-on-media">
          {stream.host.display_name}
        </p>
        <p className="truncate text-caption text-on-media-soft">
          {stream.title}
        </p>
      </div>
      {!stream.followed && leading === "live" ? (
        <Pressable
          type="button"
          onClick={() => onFollow(true)}
          className="inline-flex h-7 cursor-pointer items-center rounded-pill border border-on-media-soft px-3 text-micro font-semibold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
        >
          {t("Follow")}
        </Pressable>
      ) : null}
      {leading === "live" ? (
        <LiveBadge />
      ) : (
        <span className="inline-flex items-center gap-1.5 text-micro font-semibold text-on-media">
          <span
            aria-hidden
            className="size-1.5 rounded-pill bg-on-media-soft"
          />

          {t("Replay")}
        </span>
      )}
      <ViewerCount count={stream.viewers} plain className="px-1" />
      {onMore ? (
        <Pressable
          type="button"
          aria-label={t("More")}
          onClick={onMore}
          className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
        >
          <Ellipsis size={22} aria-hidden />
        </Pressable>
      ) : null}
      <Pressable
        type="button"
        aria-label={t("Close")}
        onClick={onClose}
        className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
      >
        <X size={22} aria-hidden />
      </Pressable>
    </header>
  );
}

function ConnectingRoom({ onClose }: { onClose: () => void }) {
  const t = useT();
  return (
    <RoomDialog label={t("Live")} onClose={onClose}>
      <RoomCard loading>
        <div data-testid="live-connecting" aria-busy="true">
          <div
            className="absolute inset-x-4 top-4 flex items-center gap-2"
            aria-hidden
          >
            <SkeletonBlock onMedia className="rounded-pill size-8" />
            <div className="flex flex-1 flex-col gap-2">
              <SkeletonBlock onMedia className="h-2 w-[72px] rounded-pill" />
              <SkeletonBlock onMedia className="h-2 w-[110px] rounded-pill" />
            </div>
            <SkeletonBlock onMedia className="h-6 w-[52px] rounded-pill" />
            <SkeletonBlock onMedia className="h-6 w-[52px] rounded-pill" />
            <SkeletonBlock onMedia className="rounded-pill size-6" />
          </div>
          <RoomBanner>{t("Connecting to the live…")}</RoomBanner>
          <div
            className="absolute inset-x-4 bottom-[88px] flex flex-col gap-3"
            aria-hidden
          >
            <SkeletonBlock onMedia className="h-7 w-[136px] rounded-pill" />
            {[0, 1, 2].map((i) => (
              <div key={i} className="flex items-center gap-3">
                <SkeletonBlock onMedia className="rounded-pill size-6" />
                <div className="flex flex-col gap-2">
                  <SkeletonBlock
                    onMedia
                    className="h-2 w-[56px] rounded-pill"
                  />
                  <SkeletonBlock
                    onMedia
                    className="h-2 w-[150px] rounded-pill"
                  />
                </div>
              </div>
            ))}
          </div>
          <div
            className="absolute inset-x-4 bottom-6 flex items-center gap-3 md:inset-x-7"
            aria-hidden
          >
            <SkeletonBlock onMedia className="h-10 flex-1 rounded-pill" />
            <SkeletonBlock onMedia className="rounded-pill size-6" />
            <SkeletonBlock onMedia className="rounded-pill size-6" />
          </div>
        </div>
      </RoomCard>
    </RoomDialog>
  );
}

function EndedRoom({
  stream,
  onClose,
}: {
  stream: LiveStream;
  onClose: () => void;
}) {
  const t = useT();
  return (
    <RoomDialog label={t("Live ended")} onClose={onClose}>
      <RoomCard>
        <RoomMedia poster={stream.cover_url} dim />
        <HostHeader
          stream={stream}
          leading="replay"
          onFollow={() => undefined}
          onClose={onClose}
        />
        <div
          data-testid="live-ended"
          className="absolute inset-x-4 top-[88px] z-20 flex flex-col gap-3"
        >
          <p
            role="status"
            className="flex h-10 items-center gap-2 rounded-xl bg-immersive-card/95 px-3 text-caption text-on-media"
          >
            <Check size={16} aria-hidden />

            {t("This live has ended")}
          </p>
          <Link
            href={RUNWAYS}
            className="inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-accent text-body font-bold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
          >
            {t("Back to Runways")}
          </Link>
        </div>
      </RoomCard>
    </RoomDialog>
  );
}

function LiveRoom({
  stream,
  comments,
  reconnecting,
  onSend,
  onReact,
  onFollow,
  onClose,
  viewerUsername,
}: {
  viewerUsername?: string | null;
  stream: LiveStream;
  comments: ReturnType<typeof useLiveViewer>["state"]["comments"];
  reconnecting: boolean;
  onSend: (body: string) => Promise<void>;
  onReact: (kind: "heart" | "applause" | "fire") => void;
  onFollow: (on: boolean) => void;
  onClose: () => void;
}) {
  const t = useT();
  const [text, setText] = useState("");
  const [sending, setSending] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const hearts = useHearts();
  const [reporting, setReporting] = useState<
    { kind: "stream" } | { kind: "comment"; comment: LiveComment } | null
  >(null);
  const own = viewerUsername === stream.host.username;
  const looks = useLiveLooks(stream.id, true);
  const [opened, setOpened] = useState<LiveLook | null>(null);
  const chat = stream.load?.chat ?? "open";

  const send = async () => {
    const body = text.trim();
    if (!body || sending) return;
    setSending(true);
    setProblem(null);
    try {
      await onSend(body);
      setText("");
    } catch (error) {
      setProblem(
        error instanceof ApiError && error.code === "comments_off"
          ? "The host turned comments off"
          : error instanceof ApiError && error.status === 429
            ? "Slow down a little"
            : "Couldn't send your comment",
      );
    } finally {
      setSending(false);
    }
  };

  const look = stream.look;
  return (
    <RoomDialog
      label={t("{name}: {text}", {
        name: stream.host.display_name,
        text: stream.title,
      })}
      onClose={onClose}
    >
      <RoomCard>
        <RoomMedia
          poster={stream.cover_url}
          manifest={stream.playback?.manifest_url}
          unavailable={stream.playback?.unavailable}
        />
        <HostHeader
          stream={stream}
          leading="live"
          onFollow={onFollow}
          onMore={own ? undefined : () => setReporting({ kind: "stream" })}
          onClose={onClose}
        />
        {reconnecting ? <RoomBanner>{tNow("Reconnecting…")}</RoomBanner> : null}
        <LoadNotice load={stream.load} />
        <div className="absolute end-4 top-[76px] z-20 flex flex-col gap-2">
          {REACTIONS.map((r) => (
            <Pressable
              key={r.kind}
              type="button"
              aria-label={r.label}
              onClick={() => {
                onReact(r.kind);
                if (r.kind === "heart") hearts.add();
              }}
              className="grid size-9 cursor-pointer place-items-center rounded-pill text-body-lg transition-transform duration-120 ease-standard hover:scale-110 active:scale-95 motion-reduce:transition-none motion-reduce:hover:scale-100"
            >
              <span aria-hidden>{r.glyph}</span>
            </Pressable>
          ))}
        </div>
        {looks.length > 0 ? (
          <LookRail looks={looks} onOpen={setOpened} />
        ) : look ? (
          <Link
            href={`/p/${look.post_id}`}
            data-testid="live-look"
            className="absolute bottom-[258px] start-4 z-20 inline-flex h-9 max-w-[calc(100%-32px)] cursor-pointer items-center gap-2 rounded-pill border border-on-media-soft bg-media-pill px-3 text-caption font-semibold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/60 active:bg-scrim motion-reduce:transition-none"
          >
            <Shirt size={16} aria-hidden />
            <span className="truncate">
              {look.title}
              {look.price_minor !== null
                ? ` · ${formatMoney(look.price_minor, look.currency)}`
                : ""}
            </span>
            <ChevronRight size={14} aria-hidden />
          </Link>
        ) : null}
        {comments.length === 0 ? (
          <p
            data-testid="live-empty"
            className="absolute inset-x-4 bottom-[100px] z-10 text-body text-on-media"
          >
            {t("Be the first to say hi")}
          </p>
        ) : (
          <RoomComments
            comments={comments}
            hostUsername={stream.host.username}
            onReport={(c) =>
              viewerUsername && c.author.username !== viewerUsername
                ? () => setReporting({ kind: "comment", comment: c })
                : undefined
            }
            className="bottom-[96px]"
          />
        )}
        <form
          className="absolute inset-x-4 bottom-6 z-20 md:inset-x-7"
          onSubmit={(e) => {
            e.preventDefault();
            void send();
          }}
        >
          {problem ? (
            <p role="alert" className="mb-2 text-caption text-on-media">
              {problem}
            </p>
          ) : null}
          <div className="flex items-center gap-3">
            {stream.comments_enabled && (own || chat === "open") ? (
              <MediaInput
                type="text"
                aria-label={t("Add a comment")}
                placeholder={t("Add a comment")}
                value={text}
                maxLength={200}
                onChange={(e) => setText(e.target.value)}
                className="h-[42px] min-w-0 flex-1 rounded-pill border border-on-media-soft px-page transition-colors duration-120 ease-standard focus-visible:border-on-media motion-reduce:transition-none"
              />
            ) : (
              <p className="flex h-[42px] flex-1 items-center rounded-pill border border-on-media-soft px-page text-body text-on-media-soft">
                {stream.comments_enabled
                  ? chat === "closed"
                    ? tNow("Chat is closed in this full room")
                    : tNow("Chat is for followers in this full room")
                  : tNow("Comments are off")}
              </p>
            )}
            <span className="relative">
              <Pressable
                type="button"
                aria-label={t("Send a heart")}
                onClick={() => {
                  onReact("heart");
                  hearts.add();
                }}
                className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 motion-reduce:transition-none"
              >
                <Heart size={22} aria-hidden />
              </Pressable>
              {hearts.bursts.map((b) => (
                <Heart
                  key={b}
                  size={20}
                  aria-hidden
                  className={clsx(styles.heart, "fill-accent text-accent")}
                />
              ))}
            </span>
            <Pressable
              type="submit"
              aria-label={t("Send comment")}
              disabled={
                text.trim() === "" ||
                sending ||
                !stream.comments_enabled ||
                (!own && chat !== "open")
              }
              className="grid size-9 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/40 active:bg-scrim/60 disabled:cursor-not-allowed disabled:opacity-40 disabled:hover:bg-transparent motion-reduce:transition-none"
            >
              <Send size={22} aria-hidden />
            </Pressable>
          </div>
        </form>
        {opened ? (
          <LiveLookCard look={opened} onClose={() => setOpened(null)} />
        ) : null}
      </RoomCard>
      {reporting ? (
        <ReportDialog
          open
          onOpenChange={(open) => {
            if (!open) setReporting(null);
          }}
          subject={
            reporting.kind === "stream"
              ? { kind: "live", id: stream.id }
              : { kind: "live", id: `live_comment:${reporting.comment.id}` }
          }
          blockTarget={
            reporting.kind === "stream"
              ? {
                  username: stream.host.username,
                  name: stream.host.display_name,
                  avatarUrl: stream.host.avatar_url,
                }
              : {
                  username: reporting.comment.author.username,
                  name: reporting.comment.author.display_name,
                  avatarUrl: reporting.comment.author.avatar_url,
                }
          }
          // A blocked host's stream leaves with the room, as after Block; a
          // blocked commenter's lines leave through the post-block step.
          onBlocked={reporting.kind === "stream" ? onClose : undefined}
        />
      ) : null}
    </RoomDialog>
  );
}

const REMIND_KEY = (id: string) => `apparule.live.remind.${id}`;

function Upcoming({
  stream,
  onEnd,
}: {
  stream: LiveStream;
  /** Set for the host: their own stream that is not live can be ended. */
  onEnd?: () => Promise<void>;
}) {
  const t = useT();
  const { showToast } = useToasts();
  const [reminded, setReminded] = useState(() => {
    try {
      return window.localStorage.getItem(REMIND_KEY(stream.id)) === "1";
    } catch {
      return false;
    }
  });
  const when = stream.scheduled_at
    ? tNow("{day} at {clock}", {
        day: formatDay(stream.scheduled_at),
        clock: formatClock(stream.scheduled_at),
      })
    : null;
  if (onEnd) {
    return (
      <StatePage
        title={t("Live")}
        back={BACK}
        testId="live-upcoming-host"
        state="upcoming"
      >
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="empty"
          icon={Radio}
          title={t("Your stream is not live")}
          body={t("End it to start a new one.")}
          actionLabel={t("End Live Stream")}
          onAction={() => void onEnd()}
        />
      </StatePage>
    );
  }
  return (
    <StatePage
      title={t("Live")}
      back={BACK}
      testId="live-upcoming"
      state="upcoming"
    >
      <AdsStateMessage
        bodyClassName="max-w-[280px]"
        kind="empty"
        icon={Radio}
        title={t("{displayName} is not live yet", {
          displayName: stream.host.display_name,
        })}
        body={
          when
            ? t(
                "The runway show starts {when}. We will remind you when it begins.",
                { when: when },
              )
            : t("We will remind you when it begins.")
        }
        actionLabel={reminded ? t("Reminder Set") : t("Remind Me")}
        onAction={() => {
          const next = !reminded;
          setReminded(next);
          try {
            window.localStorage.setItem(
              REMIND_KEY(stream.id),
              next ? "1" : "0",
            );
          } catch {
            // The reminder stays for this visit only.
          }
          showToast({
            kind: "success",
            message: next
              ? tNow("We'll remind you when it begins")
              : tNow("Reminder removed"),
          });
        }}
      />
    </StatePage>
  );
}

export function LiveViewerScreen({ id }: { id: string }) {
  const t = useT();
  const leave = useLeave();
  const { account } = useAuth();
  const { state, retry, send, react, setFollow, endOwn } = useLiveViewer(id);
  const stream = state.stream;

  if (state.phase === "loading") return <ConnectingRoom onClose={leave} />;
  if (state.phase === "live" && stream) {
    return (
      <LiveRoom
        stream={stream}
        comments={state.comments}
        reconnecting={state.reconnecting}
        onSend={send}
        onReact={react}
        onFollow={(on) => void setFollow(stream.host.username, on)}
        onClose={leave}
        viewerUsername={account?.username ?? null}
      />
    );
  }
  if (state.phase === "ended" && stream) {
    return <EndedRoom stream={stream} onClose={leave} />;
  }
  if (state.phase === "ticket") {
    return (
      <TicketGate
        title={stream?.title ?? tNow("This show")}
        eventId={state.ticketEventId ?? null}
        back={BACK}
      >
        <PressAccessPanel liveId={id} onApproved={retry} />
      </TicketGate>
    );
  }
  if (state.phase === "upcoming" && stream) {
    const own =
      account?.username !== undefined &&
      account.username === stream.host.username &&
      stream.status === "preparing";
    return <Upcoming stream={stream} onEnd={own ? endOwn : undefined} />;
  }
  if (state.phase === "ended") {
    return (
      <StatePage
        title={t("Live")}
        back={BACK}
        testId="live-ended-page"
        state="ended"
      >
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="empty"
          icon={Check}
          title={t("This live has ended")}
          body={t("You can watch the replay once the host posts it.")}
          actionLabel={t("Back to Runways")}
          actionHref={RUNWAYS}
        />
      </StatePage>
    );
  }
  if (state.phase === "unavailable") {
    return (
      <StatePage
        title={t("Live")}
        back={BACK}
        testId="live-unavailable"
        state="denied"
      >
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Lock}
          title={t("This stream isn't available")}
          body={t(
            "It may have ended, or the host has stopped sharing it with you.",
          )}
          actionLabel={t("Browse Runways")}
          actionHref={RUNWAYS}
        />
      </StatePage>
    );
  }
  return (
    <StatePage title={t("Live")} back={BACK} testId="live-error" state="error">
      <AdsStateMessage
        bodyClassName="max-w-[280px]"
        kind={state.offline ? "offline" : "error"}
        title={t("Couldn't load this live")}
        body={t("Check your connection and try again.")}
        actionLabel={t("Try Again")}
        onAction={retry}
      />
    </StatePage>
  );
}
