"use client";

// Story viewer modal (D-1 ST1/ST2, D-7, Figma "Story Viewer"): a 9:16 card
// centred on the immersive ground with the previous and next accounts' first
// story as dimmed side cards; progress segments (5 s a photo; hold pauses;
// right and left step; Escape or down-swipe closes), header, caption, look
// tag, and a reply bar (others) or "Seen by N" strip (own, opens the viewers
// sheet). Loading, error and unavailable have their own frames. Phone: the
// card fills the screen above a 64px bottom bar.
import { MediaInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { useCallback, useEffect, useRef, useState } from "react";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import Image from "next/image";
import { CircleAlert, ChevronRight, Heart, Send, Shirt, X } from "lucide-react";
import type { Story, StoryStop } from "@/models";
import { formatAgo, formatMoney } from "@/lib/format";
import { storiesRepo } from "@/models/repositories/stories-repo";
import {
  useStoryViewer,
  useStoryViewers,
} from "@/controllers/use-story-viewer";
import { Button } from "@/components/ui/Button";
import { Avatar } from "@/components/ui/Avatar";
import { StoryRing } from "@/components/ui/StoryRing";
import { useToasts } from "../toast-context";
import { ReportDialog } from "../safety/ReportDialog";
import { StoryViewersSheet } from "./StoryViewersSheet";
import { StoryAdBody } from "./StoryAdBody";
import { IconControl, Segments, SideCard } from "./story-viewer-parts";
import { usePrefersReducedMotion } from "@/components/reels/use-media-query";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const PHOTO_MS = 5000;
const TICK_MS = 50;

export interface StoryViewerDialogProps {
  /** The key of the open stop: an account's username, or a sponsored group's ad key; null closes the modal. */
  username: string | null;
  /** Tray order, for stepping to the previous and next stop (an account, or a sponsored group). */
  accounts: StoryStop[];
  ownUsername: string | null;
  onNavigate: (username: string) => void;
  onClose: () => void;
  /** The look tag opens that post (the feed's post modal). */
  onOpenLook: (postId: string) => void;
  /** The viewer finished an account's stories (its ring turns grey). */
  onAccountSeen: (username: string) => void;
  /** An own story was deleted. */
  onDeleted: () => void;
  /** The viewer hid a sponsored group's ad: it leaves the tray. */
  onAdHidden?: (serveId: string) => void;
}

export function StoryViewerDialog(props: StoryViewerDialogProps) {
  const t = useT();
  const { username, onClose } = props;
  return (
    <RadixDialog.Root
      open={username !== null}
      onOpenChange={(open) => {
        if (!open) onClose();
      }}
    >
      <RadixDialog.Portal>
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="story-viewer"
          className="fixed inset-0 z-40 flex items-center justify-center bg-immersive text-on-media outline-none [--card-h:min(741px,calc(100dvh-108px))]"
        >
          <RadixDialog.Title className="sr-only">
            {username
              ? props.accounts.find((a) => a.username === username)?.ad
                ? t("Sponsored")
                : t("Story by {username}", { username: username })
              : t("Story")}
          </RadixDialog.Title>
          {username ? (
            props.accounts.find((a) => a.username === username)?.ad ? (
              <StoryAdBody key={username} {...props} username={username} />
            ) : (
              <ViewerBody key={username} {...props} username={username} />
            )
          ) : null}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

/** First story of a neighbouring account, shown dimmed beside the card. */
function useCoverOf(stop: StoryStop | undefined) {
  const username = stop && !stop.ad ? stop.username : undefined;
  const [cover, setCover] = useState<{ username: string; url: string } | null>(
    null,
  );
  useEffect(() => {
    if (!username) return;
    let cancelled = false;
    storiesRepo.forAccount(username).then(
      (page) => {
        const first = page.items.find((s) => !s.seen) ?? page.items[0];
        if (!cancelled && first) {
          setCover({ username, url: first.media_url });
        }
      },
      () => undefined,
    );
    return () => {
      cancelled = true;
    };
  }, [username]);
  // A sponsored group has no stories to fetch: its own picture is the peek.
  if (stop?.ad) return stop.ad.media_url ?? null;
  return cover && cover.username === username ? cover.url : null;
}

function ViewerBody({
  username,
  accounts,
  ownUsername,
  onNavigate,
  onClose,
  onOpenLook,
  onAccountSeen,
  onDeleted,
}: StoryViewerDialogProps & { username: string }) {
  const t = useT();
  const { stories, status, retry, markSeen, remove, reply } =
    useStoryViewer(username);
  const { showToast } = useToasts();
  const reduced = usePrefersReducedMotion();
  const isOwn = username === ownUsername;

  const names = accounts.map((a) => a.username);
  const position = names.indexOf(username);
  const self = accounts[position];
  const prevName = position > 0 ? names[position - 1] : undefined;
  const nextName =
    position >= 0 && position < names.length - 1
      ? names[position + 1]
      : undefined;
  const prevCover = useCoverOf(
    position > 0 ? accounts[position - 1] : undefined,
  );
  const nextCover = useCoverOf(
    position >= 0 ? accounts[position + 1] : undefined,
  );

  const [stepped, setIndex] = useState<number | null>(null);
  const [progress, setProgressState] = useState(0);
  const progressRef = useRef(0);
  const setProgress = useCallback((value: number) => {
    progressRef.current = value;
    setProgressState(value);
  }, []);
  const [held, setHeld] = useState(false);
  const [viewersOpen, setViewersOpen] = useState(false);
  const [reportOpen, setReportOpen] = useState(false);
  const [menuOpen, setMenuOpen] = useState(false);
  const [replyText, setReplyText] = useState("");
  const [replyFocused, setReplyFocused] = useState(false);
  const [hearted, setHearted] = useState(false);

  // Start at the first unseen story of another account's set.
  const firstUnseen = isOwn ? -1 : stories.findIndex((s) => !s.seen);
  const startAt = firstUnseen > 0 && stepped === null ? firstUnseen : 0;
  const index = stepped ?? startAt;
  const safeIndex = Math.min(index, Math.max(stories.length - 1, 0));
  const story: Story | undefined = stories[safeIndex];
  const viewers = useStoryViewers(isOwn && story ? story.id : null);
  const paused = held || viewersOpen || menuOpen || reportOpen || replyFocused;

  // Seen marks (POST /stories/views) for others' stories.
  const storyId = story?.id;
  useEffect(() => {
    if (storyId && !isOwn) markSeen(storyId);
  }, [storyId, isOwn, markSeen]);

  const goAccount = useCallback(
    (name: string | undefined) => {
      if (name) onNavigate(name);
      else onClose();
    },
    [onNavigate, onClose],
  );

  const next = useCallback(() => {
    setProgress(0);
    if (safeIndex < stories.length - 1) {
      setIndex(safeIndex + 1);
    } else {
      onAccountSeen(username);
      goAccount(nextName);
    }
  }, [
    safeIndex,
    stories.length,
    onAccountSeen,
    username,
    goAccount,
    nextName,
    setProgress,
  ]);

  const prev = useCallback(() => {
    setProgress(0);
    if (safeIndex > 0) setIndex(safeIndex - 1);
    else goAccount(prevName);
  }, [safeIndex, goAccount, prevName, setProgress]);

  // Photo timer: 5 s a story, paused while held, replying or a sheet is open.
  const nextRef = useRef(next);
  useEffect(() => {
    nextRef.current = next;
  }, [next]);
  useEffect(() => {
    if (status !== "ready" || paused || !storyId) return;
    const timer = setInterval(() => {
      const value = progressRef.current + TICK_MS / PHOTO_MS;
      if (value >= 1) nextRef.current();
      else setProgress(value);
    }, TICK_MS);
    return () => clearInterval(timer);
  }, [status, paused, storyId, setProgress]);

  // Pause while the tab is hidden.
  useEffect(() => {
    const onVisibility = () => setHeld(document.hidden);
    document.addEventListener("visibilitychange", onVisibility);
    return () => document.removeEventListener("visibilitychange", onVisibility);
  }, []);

  // Keyboard: arrows step (Escape closes through the dialog).
  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (viewersOpen || menuOpen || reportOpen) return;
      const target = e.target as HTMLElement;
      if (target.tagName === "INPUT") return;
      if (e.key === "ArrowRight") next();
      else if (e.key === "ArrowLeft") prev();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [next, prev, viewersOpen, menuOpen, reportOpen]);

  const touchStart = useRef<number | null>(null);

  const sendReply = async (input: { body?: string; reaction?: string }) => {
    if (!story) return;
    try {
      await reply(story.id, input);
      if (input.reaction) setHearted(true);
      if (input.body) {
        setReplyText("");
        showToast({ kind: "success", message: N_("Reply sent") });
      }
    } catch {
      showToast({ kind: "error", message: N_("Couldn't send your reply") });
    }
  };

  const segments = Math.max(stories.length, status === "ready" ? 1 : 5);
  const viewerCount = viewers.data?.seen_count ?? 0;

  return (
    <>
      {/* side cards: previous and next account */}
      {status !== "unavailable" ? (
        <>
          <SideCard url={prevCover} side="left" onClick={() => prev()} />
          <SideCard url={nextCover} side="right" onClick={() => next()} />
        </>
      ) : null}

      <div className="flex flex-col items-center max-md:contents">
        {status === "ready" && story ? (
          <div
            data-testid="story-card"
            className={clsx(
              "relative isolate overflow-hidden bg-immersive-card",
              "max-md:fixed max-md:inset-x-0 max-md:top-0 max-md:bottom-16",
              "md:h-[var(--card-h)] md:w-[calc(var(--card-h)*0.5625)] md:rounded-card",
            )}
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
            <Image
              src={story.media_url}
              alt={story.text_overlay ?? t("Story")}
              fill
              priority
              sizes="(max-width: 743px) 100vw, 420px"
              className="object-cover"
            />
            <div
              aria-hidden
              className="absolute inset-x-0 top-0 h-28 bg-gradient-to-b from-immersive-card to-transparent"
            />
            <div
              aria-hidden
              className="absolute inset-x-0 bottom-0 h-44 bg-gradient-to-t from-immersive-card via-immersive-card/80 to-transparent"
            />

            {/* tap zones: left third back, the rest forward */}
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
              count={segments}
              current={safeIndex}
              progress={progress}
              reduced={reduced}
            />
            <header className="absolute inset-x-4 top-5 z-20 flex items-center gap-3">
              <StoryRing
                kind="unseen"
                size={32}
                name={self?.display_name ?? username}
                src={self?.avatar_url}
              />
              <div className="flex min-w-0 flex-1 flex-col">
                <span className="truncate font-display text-body font-bold text-on-media">
                  {self?.display_name ?? username}
                </span>
                <span className="text-micro text-on-media-soft">
                  {formatAgo(story.created_at)}
                </span>
              </div>
              <IconControl
                label={t("More options")}
                onClick={() => setMenuOpen((v) => !v)}
              >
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
            {menuOpen ? (
              <StoryMenu
                isOwn={isOwn}
                onClose={() => setMenuOpen(false)}
                onViewers={() => {
                  setMenuOpen(false);
                  setViewersOpen(true);
                }}
                onReport={() => {
                  setMenuOpen(false);
                  setReportOpen(true);
                }}
              />
            ) : null}

            <div className="absolute inset-x-4 bottom-4 z-20 flex flex-col items-start gap-4">
              {story.text_overlay ? (
                <p className="text-body-lg text-on-media md:text-body">
                  {story.text_overlay}
                </p>
              ) : null}
              {story.look ? (
                <Pressable
                  type="button"
                  onClick={() => onOpenLook(story.look!.post_id)}
                  className="flex h-11 max-w-full cursor-pointer items-center gap-2 rounded-pill border border-on-media-soft bg-media-pill px-3 text-body font-semibold text-on-media transition-colors duration-120 ease-standard hover:bg-scrim/60 active:bg-scrim motion-reduce:transition-none"
                >
                  <Shirt size={18} aria-hidden />
                  <span className="truncate">
                    {story.look.title}
                    {story.look.price_minor !== null
                      ? ` · ${formatMoney(story.look.price_minor, story.look.currency)}`
                      : ""}
                  </span>
                  <ChevronRight size={16} aria-hidden />
                </Pressable>
              ) : null}
            </div>
          </div>
        ) : status === "loading" ? (
          <div
            aria-busy="true"
            data-testid="story-loading"
            className={clsx(
              "relative isolate overflow-hidden bg-immersive-card",
              "max-md:fixed max-md:inset-x-0 max-md:top-0 max-md:bottom-16",
              "md:h-[var(--card-h)] md:w-[calc(var(--card-h)*0.5625)] md:rounded-card",
            )}
          >
            <Segments count={5} current={2} progress={0.25} reduced />
            <div className="absolute inset-x-4 top-5 flex items-center gap-3">
              <span className="size-8 shrink-0 rounded-pill bg-on-media/20" />
              <span className="flex flex-col gap-1.5">
                <span className="h-2 w-28 rounded-pill bg-on-media/20" />
                <span className="h-2 w-20 rounded-pill bg-on-media/20" />
              </span>
            </div>
            <span className="absolute inset-0 -z-10 bg-on-media/10" />
          </div>
        ) : (
          <div className="relative z-20 flex w-[min(389px,calc(100vw-32px))] flex-col items-center rounded-card bg-bg px-8 py-10 text-center">
            {status === "error" ? (
              <>
                <span className="mb-2 grid size-[60px] place-items-center rounded-pill bg-raised text-error">
                  <CircleAlert size={24} aria-hidden />
                </span>
                <h2 className="font-display text-body-lg font-bold text-text">
                  {isOwn
                    ? t("Couldn't load your story")
                    : t("Couldn't load this story")}
                </h2>
                <p className="mt-1 text-body text-text-2">
                  {t("Check your connection and try again.")}
                </p>
                <Button size="sm" className="mt-4" onClick={retry}>
                  {t("Try Again")}
                </Button>
              </>
            ) : (
              <>
                <h2 className="font-display text-body-lg font-bold text-text">
                  {t("This story isn't available")}
                </h2>
                <p className="mt-1 text-body text-text-2">
                  {t("It may have ended, or it is only for followers.")}
                </p>
                <Button
                  kind="secondary"
                  size="sm"
                  className="mt-4"
                  onClick={onClose}
                >
                  {t("Close")}
                </Button>
              </>
            )}
          </div>
        )}

        {/* below the card: reply bar (others) or Seen by (own) */}
        {status === "ready" && story ? (
          isOwn ? (
            <Pressable
              type="button"
              onClick={() => setViewersOpen(true)}
              className={clsx(
                "flex cursor-pointer items-center gap-3 text-start text-on-media",
                "max-md:fixed max-md:inset-x-0 max-md:bottom-0 max-md:h-16 max-md:bg-immersive max-md:px-4",
                "md:mt-3 md:w-[calc(var(--card-h)*0.5625)]",
              )}
            >
              <span className="flex -space-x-3">
                {(viewers.data?.items ?? []).slice(0, 3).map((v) => (
                  <span
                    key={v.account.username}
                    className="rounded-pill border-2 border-immersive"
                  >
                    <Avatar
                      size={32}
                      name={v.account.display_name}
                      src={v.account.avatar_url}
                    />
                  </span>
                ))}
              </span>
              <span className="flex flex-col">
                <span className="font-display text-body font-bold">
                  {t("Seen by")} {viewerCount}
                </span>
                <span className="text-micro text-on-media-soft">
                  {viewers.data?.reaction_count ?? 0} {t("reactions")}
                </span>
              </span>
            </Pressable>
          ) : (
            <form
              className={clsx(
                "flex items-center gap-3",
                "max-md:fixed max-md:inset-x-0 max-md:bottom-0 max-md:h-16 max-md:bg-immersive max-md:px-4",
                "md:mt-3 md:w-[calc(var(--card-h)*0.5625)]",
              )}
              onSubmit={(e) => {
                e.preventDefault();
                if (replyText.trim())
                  void sendReply({ body: replyText.trim() });
              }}
            >
              <MediaInput
                aria-label={t("Send message")}
                placeholder={t("Send message")}
                value={replyText}
                maxLength={500}
                onChange={(e) => setReplyText(e.target.value)}
                onFocus={() => setReplyFocused(true)}
                onBlur={() => setReplyFocused(false)}
                className="h-11 min-w-0 flex-1 rounded-pill border border-on-media-soft px-4 focus-visible:border-on-media focus-visible:ring-2 focus-visible:ring-accent"
              />
              <IconControl
                label={hearted ? t("Reaction sent") : t("Send a heart")}
                pressed={hearted}
                onClick={() => void sendReply({ reaction: "heart" })}
              >
                <Heart
                  size={24}
                  aria-hidden
                  className={clsx(hearted && "fill-on-media")}
                />
              </IconControl>
              <IconControl
                label={t("Send reply")}
                disabled={!replyText.trim()}
                onClick={() => {
                  if (replyText.trim())
                    void sendReply({ body: replyText.trim() });
                }}
              >
                <Send size={24} aria-hidden />
              </IconControl>
            </form>
          )
        ) : null}
      </div>

      {status === "error" || status === "unavailable" ? (
        <div
          className="absolute start-1/2 top-[calc(50%-var(--card-h)/2+8px)] w-[calc(var(--card-h)*0.5625-32px)] -translate-x-1/2 rtl:translate-x-1/2 max-md:top-2 max-md:w-[calc(100%-32px)]"
          aria-hidden
        >
          <Segments count={5} current={2} progress={0.25} reduced floating />
        </div>
      ) : null}
      {/* close for loading and error frames (no card header) */}
      {status !== "ready" ? (
        <Pressable
          type="button"
          aria-label={t("Close")}
          onClick={onClose}
          className="absolute end-6 top-6 z-30 grid size-11 cursor-pointer place-items-center rounded-pill text-on-media-soft transition-colors duration-120 ease-standard hover:bg-on-media/10 hover:text-on-media active:bg-on-media/20 motion-reduce:transition-none"
        >
          <X size={24} aria-hidden />
        </Pressable>
      ) : null}

      {!isOwn && story && username ? (
        <ReportDialog
          open={reportOpen}
          onOpenChange={setReportOpen}
          subject={{ kind: "story", id: story.id }}
          blockTarget={{
            username,
            name: self?.display_name ?? username,
            avatarUrl: self?.avatar_url,
          }}
          // A blocked author's stories leave with the viewer, as after Block.
          onBlocked={onClose}
        />
      ) : null}
      {isOwn && story ? (
        <StoryViewersSheet
          open={viewersOpen}
          onOpenChange={setViewersOpen}
          state={viewers}
          onDelete={async () => {
            try {
              const left = await remove(story.id);
              setViewersOpen(false);
              onDeleted();
              showToast({ kind: "neutral", message: N_("Story deleted") });
              if (left === 0) onClose();
              else setProgress(0);
            } catch {
              showToast({
                kind: "error",
                message: N_("Couldn't delete the story"),
              });
            }
          }}
        />
      ) : null}
    </>
  );
}

function StoryMenu({
  isOwn,
  onClose,
  onViewers,
  onReport,
}: {
  isOwn: boolean;
  onClose: () => void;
  onViewers: () => void;
  onReport: () => void;
}) {
  const t = useT();
  const item =
    "flex h-11 w-full cursor-pointer items-center px-4 text-start text-body transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";
  return (
    <div
      role="menu"
      aria-label={t("Story options")}
      className="absolute end-4 top-16 z-30 w-56 overflow-hidden rounded-card bg-bg text-text shadow-lg"
    >
      {isOwn ? (
        <Pressable
          role="menuitem"
          type="button"
          className={item}
          onClick={onViewers}
        >
          {t("Viewers")}
        </Pressable>
      ) : (
        <Pressable
          role="menuitem"
          type="button"
          className={clsx(item, "text-error")}
          onClick={onReport}
        >
          {t("Report Story")}
        </Pressable>
      )}
      <Pressable
        role="menuitem"
        type="button"
        className={item}
        onClick={onClose}
      >
        {t("Cancel")}
      </Pressable>
    </div>
  );
}
