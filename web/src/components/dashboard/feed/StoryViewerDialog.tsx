"use client";

// Story viewer modal (D-1 ST1/ST2, D-7, Figma "Story Viewer"): a 9:16 card
// centred on the immersive ground with the previous and next accounts' first
// story as dimmed side cards; progress segments (5 s a photo; hold pauses;
// right and left step; Escape or down-swipe closes), header, caption, look
// tag, and a reply bar (others) or "Seen by N" strip (own, opens the viewers
// sheet). Loading, error and unavailable have their own frames. Phone: the
// card fills the screen above a 64px bottom bar.
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type ReactNode,
} from "react";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import Image from "next/image";
import { CircleAlert, ChevronRight, Heart, Send, Shirt, X } from "lucide-react";
import type { Story, StoryAccount } from "@/models";
import { formatAgo, formatMoney } from "@/lib/format";
import { storiesRepo } from "@/models/repositories/stories-repo";
import {
  useStoryViewer,
  useStoryViewers,
} from "@/controllers/use-story-viewer";
import { useReport } from "@/controllers/use-moderation";
import type { ReportReason } from "@/models";
import { Button } from "@/components/ui/Button";
import { StoryRing } from "@/components/ui/StoryRing";
import { useToasts } from "../toast-context";
import { StoryViewersSheet } from "./StoryViewersSheet";

const PHOTO_MS = 5000;
const TICK_MS = 50;

const REPORT_REASONS: { value: ReportReason; label: string }[] = [
  { value: "spam", label: "Spam" },
  { value: "inappropriate", label: "Inappropriate content" },
  { value: "harassment", label: "Harassment" },
  { value: "other", label: "Other" },
];

export interface StoryViewerDialogProps {
  /** The account whose stories are open; null closes the modal. */
  username: string | null;
  /** Tray order, for stepping to the previous and next account. */
  accounts: StoryAccount[];
  ownUsername: string | null;
  onNavigate: (username: string) => void;
  onClose: () => void;
  /** The look tag opens that post (the feed's post modal). */
  onOpenLook: (postId: string) => void;
  /** The viewer finished an account's stories (its ring turns grey). */
  onAccountSeen: (username: string) => void;
  /** An own story was deleted. */
  onDeleted: () => void;
}

export function StoryViewerDialog(props: StoryViewerDialogProps) {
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
            {username ? `Story by ${username}` : "Story"}
          </RadixDialog.Title>
          {username ? (
            <ViewerBody key={username} {...props} username={username} />
          ) : null}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

function usePrefersReducedMotion(): boolean {
  const [reduced, setReduced] = useState(false);
  useEffect(() => {
    const query = window.matchMedia("(prefers-reduced-motion: reduce)");
    const update = () => setReduced(query.matches);
    update();
    query.addEventListener("change", update);
    return () => query.removeEventListener("change", update);
  }, []);
  return reduced;
}

/** First story of a neighbouring account, shown dimmed beside the card. */
function useCoverOf(username: string | undefined) {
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
  const prevCover = useCoverOf(prevName);
  const nextCover = useCoverOf(nextName);

  const [stepped, setIndex] = useState<number | null>(null);
  const [progress, setProgressState] = useState(0);
  const progressRef = useRef(0);
  const setProgress = useCallback((value: number) => {
    progressRef.current = value;
    setProgressState(value);
  }, []);
  const [held, setHeld] = useState(false);
  const [viewersOpen, setViewersOpen] = useState(false);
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
  const paused = held || viewersOpen || menuOpen || replyFocused;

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
      if (viewersOpen || menuOpen) return;
      const target = e.target as HTMLElement;
      if (target.tagName === "INPUT") return;
      if (e.key === "ArrowRight") next();
      else if (e.key === "ArrowLeft") prev();
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [next, prev, viewersOpen, menuOpen]);

  const touchStart = useRef<number | null>(null);

  const sendReply = async (input: { body?: string; reaction?: string }) => {
    if (!story) return;
    try {
      await reply(story.id, input);
      if (input.reaction) setHearted(true);
      if (input.body) {
        setReplyText("");
        showToast({ kind: "success", message: "Reply sent" });
      }
    } catch {
      showToast({ kind: "error", message: "Couldn't send your reply" });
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
              alt={story.text_overlay ?? "Story"}
              fill
              priority
              sizes="(max-width: 768px) 100vw, 420px"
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
            <button
              type="button"
              aria-label="Previous story"
              onClick={prev}
              className="absolute inset-y-24 left-0 z-10 w-1/3 cursor-pointer"
            />
            <button
              type="button"
              aria-label="Next story"
              onClick={next}
              className="absolute inset-y-24 right-0 z-10 w-2/3 cursor-pointer"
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
                label="More options"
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
              <IconControl label="Close" onClick={onClose}>
                <X size={24} aria-hidden />
              </IconControl>
            </header>
            {menuOpen ? (
              <StoryMenu
                story={story}
                isOwn={isOwn}
                onClose={() => setMenuOpen(false)}
                onViewers={() => {
                  setMenuOpen(false);
                  setViewersOpen(true);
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
                <button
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
                </button>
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
                    ? "Couldn't load your story"
                    : "Couldn't load this story"}
                </h2>
                <p className="mt-1 text-body text-text-2">
                  Check your connection and try again.
                </p>
                <Button size="sm" className="mt-4" onClick={retry}>
                  Try Again
                </Button>
              </>
            ) : (
              <>
                <h2 className="font-display text-body-lg font-bold text-text">
                  This story isn&apos;t available
                </h2>
                <p className="mt-1 text-body text-text-2">
                  It may have ended, or it is only for followers.
                </p>
                <Button
                  kind="tonal"
                  size="sm"
                  className="mt-4"
                  onClick={onClose}
                >
                  Close
                </Button>
              </>
            )}
          </div>
        )}

        {/* below the card: reply bar (others) or Seen by (own) */}
        {status === "ready" && story ? (
          isOwn ? (
            <button
              type="button"
              onClick={() => setViewersOpen(true)}
              className={clsx(
                "flex cursor-pointer items-center gap-3 text-left text-on-media",
                "max-md:fixed max-md:inset-x-0 max-md:bottom-0 max-md:h-16 max-md:bg-immersive max-md:px-4",
                "md:mt-3 md:w-[calc(var(--card-h)*0.5625)]",
              )}
            >
              <span className="flex -space-x-3">
                {(viewers.data?.items ?? []).slice(0, 3).map((v) => (
                  <span
                    key={v.account.username}
                    className="size-8 overflow-hidden rounded-pill border-2 border-immersive bg-raised"
                  >
                    {v.account.avatar_url ? (
                      <Image
                        src={v.account.avatar_url}
                        alt=""
                        width={32}
                        height={32}
                        className="size-8 object-cover"
                      />
                    ) : null}
                  </span>
                ))}
              </span>
              <span className="flex flex-col">
                <span className="font-display text-body font-bold">
                  Seen by {viewerCount}
                </span>
                <span className="text-micro text-on-media-soft">
                  {viewers.data?.reaction_count ?? 0} reactions
                </span>
              </span>
            </button>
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
              <input
                aria-label="Send message"
                placeholder="Send message"
                value={replyText}
                maxLength={500}
                onChange={(e) => setReplyText(e.target.value)}
                onFocus={() => setReplyFocused(true)}
                onBlur={() => setReplyFocused(false)}
                className="h-11 min-w-0 flex-1 rounded-pill border border-on-media-soft bg-transparent px-4 text-body text-on-media outline-none placeholder:text-on-media-soft focus-visible:border-on-media focus-visible:ring-2 focus-visible:ring-accent"
              />
              <IconControl
                label={hearted ? "Reaction sent" : "Send a heart"}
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
                label="Send reply"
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
          className="absolute left-1/2 top-[calc(50%-var(--card-h)/2+8px)] w-[calc(var(--card-h)*0.5625-32px)] -translate-x-1/2 max-md:top-2 max-md:w-[calc(100%-32px)]"
          aria-hidden
        >
          <Segments count={5} current={2} progress={0.25} reduced floating />
        </div>
      ) : null}
      {/* close for loading and error frames (no card header) */}
      {status !== "ready" ? (
        <button
          type="button"
          aria-label="Close"
          onClick={onClose}
          className="absolute right-6 top-6 z-30 grid size-11 cursor-pointer place-items-center rounded-pill text-on-media-soft transition-colors duration-120 ease-standard hover:bg-on-media/10 hover:text-on-media active:bg-on-media/20 motion-reduce:transition-none"
        >
          <X size={24} aria-hidden />
        </button>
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
              showToast({ kind: "neutral", message: "Story deleted" });
              if (left === 0) onClose();
              else setProgress(0);
            } catch {
              showToast({
                kind: "error",
                message: "Couldn't delete the story",
              });
            }
          }}
        />
      ) : null}
    </>
  );
}

function Segments({
  count,
  current,
  progress,
  reduced,
  floating = false,
}: {
  count: number;
  current: number;
  progress: number;
  reduced: boolean;
  floating?: boolean;
}) {
  return (
    <div
      role="progressbar"
      aria-label="Story progress"
      aria-valuemin={0}
      aria-valuemax={count}
      aria-valuenow={current + 1}
      className={clsx(
        "z-20 flex gap-1.5",
        floating ? "relative" : "absolute inset-x-4 top-2",
      )}
    >
      {Array.from({ length: count }, (_, i) => {
        const fill = i < current ? 1 : i === current ? progress : 0;
        return (
          <span
            key={i}
            className="h-0.5 flex-1 overflow-hidden rounded-pill bg-media-track"
          >
            <span
              data-testid={i === current ? "segment-current" : undefined}
              style={{
                width: `${(reduced && i === current ? 1 : fill) * 100}%`,
              }}
              className="block h-full bg-on-media"
            />
          </span>
        );
      })}
    </div>
  );
}

function IconControl({
  label,
  onClick,
  disabled,
  pressed,
  children,
}: {
  label: string;
  onClick: () => void;
  disabled?: boolean;
  pressed?: boolean;
  children: ReactNode;
}) {
  return (
    <button
      type="button"
      aria-label={label}
      aria-pressed={pressed}
      disabled={disabled}
      onClick={onClick}
      className="relative z-20 grid size-11 shrink-0 cursor-pointer place-items-center rounded-pill text-on-media transition-colors duration-120 ease-standard hover:bg-on-media/10 active:bg-on-media/20 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
    >
      {children}
    </button>
  );
}

function SideCard({
  url,
  side,
  onClick,
}: {
  url: string | null;
  side: "left" | "right";
  onClick: () => void;
}) {
  if (!url) return null;
  return (
    <button
      type="button"
      aria-label={side === "left" ? "Previous account" : "Next account"}
      onClick={onClick}
      className={clsx(
        "absolute top-1/2 hidden -translate-y-1/2 cursor-pointer overflow-hidden rounded-card opacity-60 transition-opacity duration-120 ease-standard hover:opacity-80 motion-reduce:transition-none md:block",
        "h-[calc(var(--card-h)*0.77)] w-[calc(var(--card-h)*0.77*0.5625)]",
        side === "left"
          ? "right-[calc(50%+var(--card-h)*0.5625/2+48px)]"
          : "left-[calc(50%+var(--card-h)*0.5625/2+48px)]",
      )}
    >
      <Image src={url} alt="" fill sizes="320px" className="object-cover" />
      <span aria-hidden className="absolute inset-0 bg-immersive/40" />
    </button>
  );
}

function StoryMenu({
  story,
  isOwn,
  onClose,
  onViewers,
}: {
  story: Story;
  isOwn: boolean;
  onClose: () => void;
  onViewers: () => void;
}) {
  const { showToast } = useToasts();
  const { submitting, fileReport } = useReport();
  const [reporting, setReporting] = useState(false);
  const submit = async (reason: ReportReason) => {
    try {
      await fileReport("story", story.id, reason);
      showToast({ kind: "success", message: "Report sent — thank you" });
      onClose();
    } catch {
      showToast({ kind: "error", message: "Couldn't send the report" });
    }
  };
  const item =
    "flex h-11 w-full cursor-pointer items-center px-4 text-left text-body transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";
  return (
    <div
      role="menu"
      aria-label="Story options"
      className="absolute right-4 top-16 z-30 w-56 overflow-hidden rounded-card bg-bg text-text shadow-lg"
    >
      {isOwn ? (
        <button
          role="menuitem"
          type="button"
          className={item}
          onClick={onViewers}
        >
          Viewers
        </button>
      ) : reporting ? (
        REPORT_REASONS.map((r) => (
          <button
            key={r.value}
            role="menuitem"
            type="button"
            disabled={submitting}
            className={item}
            onClick={() => void submit(r.value)}
          >
            {r.label}
          </button>
        ))
      ) : (
        <button
          role="menuitem"
          type="button"
          className={clsx(item, "text-error")}
          onClick={() => setReporting(true)}
        >
          Report Story
        </button>
      )}
      <button role="menuitem" type="button" className={item} onClick={onClose}>
        Cancel
      </button>
    </div>
  );
}
