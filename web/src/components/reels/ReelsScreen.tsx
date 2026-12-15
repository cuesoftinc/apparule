"use client";

// ReelsScreen — RL1 on the web (pages.md D-7): a centred 9:16 player with the
// side Action Rail, a comments panel beside it (a bottom sheet on a phone or
// a narrow window), Previous and Next buttons, and keyboard, wheel and swipe
// navigation. Controllers own state; this view only composes.
import {
  useCallback,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import clsx from "clsx";
import * as RadixDialog from "@radix-ui/react-dialog";
import { useAuth } from "@/auth/AuthContext";
import { useReels, type ReelNotice } from "@/controllers/use-reels";
import type { ReelsTab } from "@/models/entities/reel";
import { ReportDialog } from "@/components/dashboard/safety/ReportDialog";
import { MenuItem } from "@/components/ui/Popover";
import { Sheet } from "@/components/ui/Sheet";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";
import { liveRepo } from "@/models/repositories/live-repo";
import { hidePost, unhidePost } from "@/controllers/not-interested";
import { ReelCommentsPanel } from "./ReelCommentsPanel";
import { ReelNavigation } from "./ReelNavigation";
import { ReelHeader, ReelPlayer } from "./ReelPlayer";
import { ReelSideActions } from "./ReelSideActions";
import {
  ReelsEmpty,
  ReelsError,
  ReelsLoading,
  ReelsNavLoading,
  ReelsRailLoading,
} from "./ReelStateMessage";
import { useMediaQuery } from "./use-media-query";
import { copyText } from "@/lib/copy-text";
import { Toast } from "@/components/ui/Toast";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { reelShareUrl } from "@/lib/reel-links";

const WHEEL_THRESHOLD = 30;
const WHEEL_COOLDOWN_MS = 480;
const NOTICE_MS = 3000;

function isEditable(target: EventTarget | null): boolean {
  if (!(target instanceof HTMLElement)) return false;
  return (
    target.isContentEditable ||
    ["INPUT", "TEXTAREA", "SELECT"].includes(target.tagName)
  );
}

function ReelToast({
  notice,
  onDismiss,
}: {
  notice: ReelNotice;
  onDismiss: () => void;
}) {
  const t = useT();
  return (
    <Toast
      kind={notice.kind}
      message={notice.message}
      autoDismissMs={NOTICE_MS}
      onDismiss={onDismiss}
      action={
        notice.undo
          ? {
              label: t("Undo"),
              onClick: () => {
                notice.undo?.();
                onDismiss();
              },
            }
          : notice.kind === "error" && notice.retry
            ? {
                label: t("Try Again"),
                onClick: () => {
                  notice.retry?.();
                  onDismiss();
                },
              }
            : undefined
      }
    />
  );
}

export function ReelsScreen({
  initialReelId = null,
}: {
  /** The Reel a tap or a shared link named; it plays first. */
  initialReelId?: string | null;
} = {}) {
  const t = useT();
  const { account } = useAuth();
  const [tab, setTab] = useState<ReelsTab>("reels");
  const [muted, setMuted] = useState(true);
  const [commentsOpen, setCommentsOpen] = useState(false);
  const [notice, setNotice] = useState<ReelNotice | null>(null);
  const [direction, setDirection] = useState<"next" | "prev" | null>(null);
  const [reportingReel, setReportingReel] = useState<string | null>(null);
  const [menuReel, setMenuReel] = useState<string | null>(null);
  const [deletingReplay, setDeletingReplay] = useState<string | null>(null);
  const commentButtonFocus = useRef<HTMLElement | null>(null);
  const stageRef = useRef<HTMLDivElement>(null);
  // The stage box: from 744 the comments sheet covers the reel it belongs
  // to, never the window's centre (the room beside the rail).
  const reelBoxRef = useRef<HTMLDivElement>(null);
  const [sheetBox, setSheetBox] = useState<{
    left: number;
    width: number;
  } | null>(null);
  const wheelLock = useRef(0);
  const phone = useMediaQuery("(max-width: 743px)");
  const bleed = useMediaQuery("(max-width: 1023px)");
  const sheetComments = useMediaQuery("(max-width: 959px)");

  const reels = useReels(tab, {
    onNotice: setNotice,
    leadId: initialReelId,
  });
  const { current, index, go: step } = reels;
  const ownReplay =
    current?.kind === "replay" &&
    current.designer.username === account?.username;
  const count = reels.reels.length;
  const dismissNotice = useCallback(() => setNotice(null), []);

  const move = useCallback(
    (delta: 1 | -1) => {
      const target = index + delta;
      if (target < 0 || target >= count) return;
      setDirection(delta === 1 ? "next" : "prev");
      step(delta);
    },
    [index, count, step],
  );

  const closeComments = useCallback(() => {
    setCommentsOpen(false);
    commentButtonFocus.current?.focus();
  }, []);

  const toggleComments = useCallback(() => {
    if (!commentsOpen) {
      commentButtonFocus.current =
        document.activeElement instanceof HTMLElement
          ? document.activeElement
          : null;
    }
    setCommentsOpen((open) => !open);
  }, [commentsOpen]);

  const changeTab = useCallback((next: ReelsTab) => {
    setTab(next);
    setDirection(null);
    setCommentsOpen(false);
  }, []);

  const share = useCallback(
    async (id: string) => {
      const url = reelShareUrl(id);
      try {
        if (navigator.share) await navigator.share({ url });
        else await copyText(url);
        reels.share(id);
        if (!navigator.share) {
          setNotice({ kind: "success", message: N_("Link copied") });
        }
      } catch {
        // A dismissed share sheet is not an error.
      }
    },
    [reels],
  );

  // Layout effects: the listeners swap in the commit that paints the list or index.
  useLayoutEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      if (e.defaultPrevented || e.metaKey || e.ctrlKey || e.altKey) return;
      if (isEditable(e.target)) return;
      if (sheetComments && commentsOpen) return;
      const key = e.key.toLowerCase();
      if (key === "arrowdown" || key === "j") {
        e.preventDefault();
        move(1);
      } else if (key === "arrowup" || key === "k") {
        e.preventDefault();
        move(-1);
      } else if (key === "m") {
        setMuted((m) => !m);
      } else if (key === "escape" && commentsOpen) {
        closeComments();
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [move, sheetComments, commentsOpen, closeComments]);

  const sheetOverReel = commentsOpen && sheetComments && !phone;
  useLayoutEffect(() => {
    if (!sheetOverReel) return;
    const measure = () => {
      const r = reelBoxRef.current?.getBoundingClientRect();
      setSheetBox(r && r.width > 0 ? { left: r.left, width: r.width } : null);
    };
    measure();
    window.addEventListener("resize", measure);
    return () => window.removeEventListener("resize", measure);
  }, [sheetOverReel]);

  // Wheel steps once per gesture; the comments list keeps its own scroll.
  useLayoutEffect(() => {
    const el = stageRef.current;
    if (!el) return;
    const onWheel = (e: WheelEvent) => {
      const target = e.target as HTMLElement | null;
      if (target?.closest("[data-testid='reel-comment-list']")) return;
      e.preventDefault();
      const now = Date.now();
      if (Math.abs(e.deltaY) < WHEEL_THRESHOLD || now < wheelLock.current) {
        return;
      }
      wheelLock.current = now + WHEEL_COOLDOWN_MS;
      move(e.deltaY > 0 ? 1 : -1);
    };
    el.addEventListener("wheel", onWheel, { passive: false });
    return () => el.removeEventListener("wheel", onWheel);
  }, [move]);

  const me = useMemo(
    () =>
      account
        ? {
            id: account.id,
            username: account.username,
            avatar_url: account.avatar_url ?? null,
          }
        : null,
    [account],
  );

  const header = <ReelHeader tab={tab} onTab={changeTab} showCreate={phone} />;

  const noticeNode = notice ? (
    <ReelToast notice={notice} onDismiss={dismissNotice} />
  ) : null;

  let stage: ReactNode;
  if (reels.loading) {
    stage = (
      <>
        <ReelsLoading bleed={bleed} />
        {header}
      </>
    );
  } else if (reels.error) {
    stage = (
      <>
        <ReelsError onRetry={reels.retry} />
        {header}
      </>
    );
  } else if (!current) {
    stage = (
      <>
        <ReelsEmpty tab={tab} />
        {header}
      </>
    );
  } else {
    const actions = (
      <ReelSideActions
        reel={current}
        tone={bleed ? "media" : "ground"}
        commentsOpen={commentsOpen}
        onLike={() => reels.toggleLike(current.id)}
        onComment={toggleComments}
        onRepost={() => reels.toggleRepost(current.id)}
        onShare={() => void share(current.id)}
        onSave={() => reels.toggleSave(current.id)}
        onMore={
          current.sponsored ||
          (current.designer.username === account?.username &&
            current.kind !== "replay")
            ? undefined
            : () => setMenuReel(current.id)
        }
      />
    );
    stage = (
      <ReelPlayer
        key={current.id}
        reel={current}
        muted={muted}
        direction={direction}
        header={header}
        rail={bleed ? actions : undefined}
        notice={noticeNode}
        onToggleMuted={() => setMuted((m) => !m)}
        onLike={() => reels.toggleLike(current.id)}
        onFollow={() => reels.toggleFollow(current.designer.username)}
        onWatched={(ms) => reels.recordWatched(current.id, ms)}
        onSwipe={move}
      />
    );
    if (!bleed) {
      stage = (
        <>
          <div className="h-full min-w-0 shrink aspect-[9/16]">{stage}</div>
          <div className="flex h-full shrink-0 flex-col justify-end">
            {actions}
          </div>
        </>
      );
    }
  }
  if (bleed && (reels.loading || reels.error || !current)) {
    stage = (
      <div className="relative size-full overflow-hidden bg-immersive">
        {stage}
      </div>
    );
  } else if (reels.loading || reels.error || !current) {
    stage = (
      <>
        <div className="relative h-full min-w-0 shrink aspect-[9/16] overflow-hidden rounded-2xl bg-immersive">
          {stage}
        </div>
        {reels.loading ? <ReelsRailLoading /> : null}
      </>
    );
  }

  const panel =
    commentsOpen && current ? (
      <ReelCommentsPanel
        key={current.id}
        reelId={current.id}
        designerId={current.designer.id}
        me={me}
        variant={sheetComments ? "sheet" : "panel"}
        onClose={closeComments}
        onCountChange={reels.bumpComments}
        className={
          sheetComments ? "h-full" : "h-full w-[340px] min-[1264px]:w-[400px]"
        }
      />
    ) : null;

  return (
    <div
      ref={stageRef}
      data-testid="reels-screen"
      className={clsx(
        "relative flex h-dvh items-center justify-center overflow-hidden bg-bg",
        // The shell leaves room for the floating tab bar below 744 px; the
        // stage runs under it, as in the phone frame.
        bleed ? "p-0" : "px-6 py-6",
        phone && "-mb-24",
      )}
    >
      <h1 className="sr-only">{t("Reels")}</h1>
      <div
        ref={reelBoxRef}
        className={clsx(
          "flex min-w-0 items-stretch",
          bleed
            ? "size-full"
            : "h-[min(1000px,calc(100dvh-48px))] max-w-full gap-5",
        )}
      >
        {stage}
        {panel && !sheetComments ? panel : null}
      </div>

      {!bleed && reels.loading ? (
        <ReelsNavLoading className="absolute end-6 top-1/2 -translate-y-1/2" />
      ) : null}

      {!bleed && !(commentsOpen && !sheetComments) && current ? (
        <ReelNavigation
          className="absolute end-6 top-1/2 -translate-y-1/2"
          canPrev={index > 0}
          canNext={index < count - 1}
          onPrev={() => move(-1)}
          onNext={() => move(1)}
        />
      ) : null}

      <Sheet
        open={menuReel !== null && current?.id === menuReel}
        onOpenChange={(open) => {
          if (!open) setMenuReel(null);
        }}
        title={t("Reel Options")}
        size="compact"
      >
        <div role="menu" aria-label={t("Reel Options")}>
          {ownReplay && current ? (
            <>
              <MenuItem
                label={
                  current.host_hidden ? t("Show Replay") : t("Hide Replay")
                }
                onSelect={() => {
                  const id = current.id;
                  const hidden = current.host_hidden !== true;
                  setMenuReel(null);
                  liveRepo.setReplayHidden(id, hidden).then(
                    () => {
                      reels.patch(id, (r) => ({ ...r, host_hidden: hidden }));
                      setNotice({
                        kind: "success",
                        message: hidden
                          ? N_("Replay hidden")
                          : N_("Replay shown"),
                      });
                    },
                    () =>
                      setNotice({
                        kind: "error",
                        message: N_("Couldn't change the replay"),
                      }),
                  );
                }}
              />
              <MenuItem
                label={t("Delete Replay")}
                destructive
                onSelect={() => {
                  setDeletingReplay(current.id);
                  setMenuReel(null);
                }}
              />
            </>
          ) : (
            <>
              <MenuItem
                label={t("Not Interested")}
                onSelect={() => {
                  const id = menuReel;
                  setMenuReel(null);
                  if (!id) return;
                  void hidePost(id).catch(() =>
                    setNotice({
                      kind: "error",
                      message: N_("Couldn't hide this post"),
                    }),
                  );
                  setNotice({
                    kind: "success",
                    message: N_("Post hidden. You'll see fewer like it."),
                    undo: () =>
                      void unhidePost(id).catch(() =>
                        setNotice({
                          kind: "error",
                          message: N_("Couldn't bring this post back"),
                        }),
                      ),
                  });
                }}
              />
              <MenuItem
                label={t("Report Reel")}
                destructive
                onSelect={() => {
                  setReportingReel(menuReel);
                  setMenuReel(null);
                }}
              />
            </>
          )}
        </div>
      </Sheet>

      <ConfirmDialog
        open={deletingReplay !== null}
        onOpenChange={(open) => {
          if (!open) setDeletingReplay(null);
        }}
        title={t("Delete this replay?")}
        body={t(
          "Viewers can no longer watch it. Your recording stays, so you can post it again.",
        )}
        confirmLabel={t("Delete Replay")}
        destructive
        onConfirm={async () => {
          const id = deletingReplay;
          setDeletingReplay(null);
          if (!id) return;
          try {
            await liveRepo.deleteReplay(id);
            reels.drop(id);
            setNotice({ kind: "success", message: N_("Replay deleted") });
          } catch {
            setNotice({
              kind: "error",
              message: N_("Couldn't delete the replay"),
            });
          }
        }}
      />

      {current && reportingReel === current.id ? (
        <ReportDialog
          open
          onOpenChange={(open) => {
            if (!open) setReportingReel(null);
          }}
          subject={{ kind: "reel", id: current.id }}
          blockTarget={{
            username: current.designer.username,
            name: current.designer.display_name,
            avatarUrl: current.designer.avatar_url,
          }}
        />
      ) : null}

      {panel && sheetComments ? (
        <RadixDialog.Root
          open
          onOpenChange={(open) => {
            if (!open) closeComments();
          }}
        >
          <RadixDialog.Portal>
            <RadixDialog.Overlay className="fixed inset-0 z-40 bg-scrim/50" />
            <RadixDialog.Content
              aria-describedby={undefined}
              data-testid="reel-comments-sheet"
              className={clsx(
                "fixed bottom-0 z-40 h-[62dvh]",
                phone || !sheetBox ? "inset-x-0" : null,
              )}
              style={
                !phone && sheetBox
                  ? { left: sheetBox.left, width: sheetBox.width }
                  : undefined
              }
            >
              <RadixDialog.Title className="sr-only">
                {t("Comments")}
              </RadixDialog.Title>
              {panel}
            </RadixDialog.Content>
          </RadixDialog.Portal>
        </RadixDialog.Root>
      ) : null}
    </div>
  );
}
