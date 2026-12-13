"use client";

// Post detail (B2 post dialog, the /p/{id} permalink and the phone post
// page; Figma "Post Detail", "Post Permalink"): media left, detail right on
// tablet and desktop (Post bar, author header, Like · Comment · Repost ·
// Share · Save, price row, caption, comments, quick reactions, composer); one
// column on a phone, where View all comments opens the comments sheet. The
// dialog splits from 1024; on a tablet (744 to 1023) it is one column, the
// picture the dialog's width with the thread under it, the composer held at
// the dialog's foot.
// States: loading skeleton, error, and the signed-out permalink with its
// Sign In to Request block. Render-only over usePost and use-reel-comments.
import { ButtonLink } from "@/components/ui/Button";
import { Button } from "@/components/ui/Button";
import { IconButton } from "@/components/ui/IconButton";
import { Pressable } from "@/components/ui/Pressable";
import { useRef, useState, type ReactNode } from "react";
import { useRouter } from "next/navigation";
import { ShareSheet } from "../feed/ShareSheet";
import { useCreateConversation } from "@/controllers/use-create-conversation";
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import {
  Check,
  ChevronLeft,
  ChevronRight,
  Lock,
  Send,
  Shirt,
  User,
  X,
} from "@/components/icons";
import type { Post } from "@/models";
import { useAuth } from "@/auth/AuthContext";
import { ModelChips } from "@/components/models/ModelChips";
import { usePost } from "@/controllers/use-post";
import {
  COMMENT_MAX,
  useReelComments,
  type CommentAuthorSeed,
} from "@/controllers/use-reel-comments";
import { useFxRates } from "@/controllers/use-fx-rates";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import { approxIn, formatAgoLong, formatMoney } from "@/lib/format";
import { MenuGlyph } from "@/components/icons/MenuGlyph";
import { useMediaQuery } from "@/components/reels/use-media-query";
import { ActionRow } from "@/components/ui/ActionRow";
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import { Avatar } from "@/components/ui/Avatar";
import { Composer, QUICK_REACTIONS } from "@/components/ui/Composer";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Sheet } from "@/components/ui/Sheet";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { maybeFirstSaveToast } from "../first-save";
import { useToasts } from "../toast-context";
import { CommentList, CommentsSkeleton } from "./CommentList";
import { ReviewsLink } from "../reviews/ReviewsDialog";
import { copyText } from "@/lib/copy-text";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

export type PostDetailVariant = "dialog" | "page";

export interface PostDetailViewProps {
  postId: string;
  /** dialog: inside PostDialog; page: the permalink body. */
  variant?: PostDetailVariant;
  /** Page variant: the viewer has no session, so Sign In to Request leads. */
  signedOut?: boolean;
  /** Signed out: like, save, repost, comment likes and replies lead here. */
  onSignInRequired?: () => void;
  onClose?: () => void;
  onBack?: () => void;
  onRequest?: (post: Post) => void;
  /** The header's More options control is passed, so a menu can open beside it. */
  onOverflow?: (post: Post, anchor?: HTMLElement) => void;
}

/**
 * Where each part sits on the two-column grid: the page and the dialog
 * split from 1024 (one column under it, the picture the full width).
 */
const PLACE = {
  page: {
    bar: "lg:col-start-2 lg:row-start-1",
    head: "lg:col-start-2 lg:row-start-2",
    media: "lg:col-start-1 lg:row-start-1 lg:row-span-4",
    body: "lg:col-start-2 lg:row-start-3",
    foot: "lg:col-start-2 lg:row-start-4",
  },
  dialog: {
    bar: "lg:col-start-2 lg:row-start-1",
    head: "lg:col-start-2 lg:row-start-2",
    media: "lg:col-start-1 lg:row-start-1 lg:row-span-4",
    body: "lg:col-start-2 lg:row-start-3",
    foot: "lg:col-start-2 lg:row-start-4",
  },
} as const;

const ICON_BTN =
  "grid size-11 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

/** The Post bar: back chevron and a centred title (phone, permalink). */
function PageBar({
  onBack,
  className,
}: {
  onBack?: () => void;
  className?: string;
}) {
  const t = useT();
  const { barProps } = useHideOnScroll({ below: 744 });
  return (
    <div
      {...barProps}
      className={clsx(
        PHONE_TOP_BAR,
        "flex h-top-bar items-center px-2",
        className,
      )}
    >
      <Pressable
        type="button"
        aria-label={t("Back")}
        onClick={onBack}
        className={ICON_BTN}
      >
        <ChevronLeft size={24} />
      </Pressable>
      <h2 className="flex-1 pe-11 text-center font-display text-body-lg font-semibold text-text">
        {t("Post")}
      </h2>
    </div>
  );
}

/** The Dialog Header: left-aligned title and Close, hairline under it. */
function DialogBar({
  onClose,
  className,
}: {
  onClose?: () => void;
  className?: string;
}) {
  const t = useT();
  return (
    <div
      className={clsx(
        "h-16 items-center gap-2 border-b border-border ps-4 pe-3 lg:h-[88px] lg:pt-6",
        className,
      )}
    >
      <h2 className="flex-1 truncate font-display text-body-lg font-bold leading-[22px] text-text">
        {t("Post")}
      </h2>
      <Pressable
        type="button"
        aria-label={t("Close")}
        onClick={onClose}
        className={ICON_BTN}
      >
        <X size={24} />
      </Pressable>
    </div>
  );
}

/**
 * One column (under 1024): the picture stops short of the screen's height so
 * the action row, the price and Request This Outfit rest above the docked
 * comment bars at first paint; the dialog leaves its own margin besides.
 */
const MEDIA_CAP = {
  page: "md:max-h-[calc(100svh-34rem)] md:min-h-64 lg:max-h-full lg:min-h-0",
  dialog: "md:max-h-[calc(100dvh-39rem)] md:min-h-64 lg:max-h-full lg:min-h-0",
} as const;

function MediaPane({
  post,
  variant,
  capped,
  className,
}: {
  post: Post;
  variant: PostDetailVariant;
  /** The docked comment bars are drawn: the picture leaves room above them. */
  capped: boolean;
  className?: string;
}) {
  const t = useT();
  const [slide, setSlide] = useState(0);
  const media = post.media;
  const index = Math.min(slide, media.length - 1);
  return (
    <div className={clsx("relative min-h-0", className)}>
      <div
        data-testid="post-detail-media"
        className={clsx(
          "relative aspect-[4/5] w-full overflow-hidden rounded-card bg-border/30",
          capped ? MEDIA_CAP[variant] : "md:max-h-full",
        )}
      >
        <Image
          src={media[index]?.url ?? ""}
          alt={media[index]?.alt_text ?? ""}
          fill
          priority
          sizes="(max-width: 743px) 100vw, 660px"
          className="object-cover object-[50%_20%]"
        />
        {media.length > 1 ? (
          <>
            <span
              data-testid="carousel-count"
              className="tnum absolute end-3 top-3 flex h-[22px] items-center rounded-pill bg-media-pill px-2 text-micro font-semibold text-on-media"
            >
              {index + 1}/{media.length}
            </span>
            {index > 0 ? (
              <IconButton
                size="sm"
                type="button"
                aria-label={t("Previous image")}
                onClick={() => setSlide(index - 1)}
                tone="float"
                className="absolute start-2 top-1/2 -translate-y-1/2"
              >
                <ChevronLeft size={18} />
              </IconButton>
            ) : null}
            {index < media.length - 1 ? (
              <IconButton
                size="sm"
                type="button"
                aria-label={t("Next image")}
                onClick={() => setSlide(index + 1)}
                tone="float"
                className="absolute end-2 top-1/2 -translate-y-1/2"
              >
                <ChevronRight size={18} />
              </IconButton>
            ) : null}
          </>
        ) : null}
      </div>
    </div>
  );
}

export function PostSkeleton({
  variant,
  signedOut,
  onBack,
  onClose,
}: Pick<PostDetailViewProps, "variant" | "signedOut" | "onBack" | "onClose">) {
  const t = useT();
  const v = variant ?? "dialog";
  return (
    <div
      aria-busy="true"
      data-testid="post-detail-loading"
      className={layoutClasses(v, signedOut ?? false)}
    >
      {v === "dialog" ? (
        <>
          <PageBar onBack={onClose} className="md:hidden" />
          <DialogBar
            onClose={onClose}
            className={clsx("hidden md:flex", PLACE.dialog.bar)}
          />
        </>
      ) : signedOut ? null : (
        <PageBar onBack={onBack} className={PLACE.page.bar} />
      )}
      <div
        className={clsx(
          "flex items-center gap-3 py-2 ps-page pe-2",
          PLACE[v].head,
        )}
      >
        <span className="grid size-9 shrink-0 place-items-center">
          <Skeleton kind="avatar" className="size-8" />
        </span>
        <span className="flex min-w-0 flex-1 flex-col gap-1.5">
          <Skeleton kind="line" className="h-3 w-28" />
          <Skeleton kind="line" className="h-2.5 w-20" />
        </span>
        {signedOut ? null : <span className="size-11 shrink-0" />}
      </div>
      <div
        className={clsx(
          "relative min-h-0",
          PLACE[v].media,
          v === "page" && !signedOut && "lg:flex lg:items-center",
          v === "dialog" &&
            "lg:flex lg:items-center lg:self-stretch lg:border-e lg:border-border lg:bg-raised",
        )}
      >
        <SkeletonBlock
          className={clsx(
            "aspect-[4/5] w-full rounded-card",
            signedOut ? "md:max-h-full" : MEDIA_CAP[v],
          )}
        />
      </div>
      <div
        className={clsx(
          "flex min-h-0 flex-col",
          v === "dialog"
            ? clsx(PLACE.dialog.body, "lg:overflow-hidden")
            : signedOut
              ? "lg:col-start-2 lg:row-start-3"
              : clsx(PLACE.page.body, "lg:overflow-hidden"),
        )}
      >
        <div className="flex h-11 items-center gap-6 px-4">
          {[0, 1, 2, 3].map((i) => (
            <Skeleton key={i} kind="line" className="h-4 w-9 rounded-pill" />
          ))}
          <Skeleton kind="line" className="ms-auto h-5 w-5 rounded-pill" />
        </div>
        <div className="flex items-center gap-x-3 px-card pb-3 pt-2">
          <Skeleton kind="line" className="h-5 w-20 rounded-pill" />
          <Skeleton kind="line" className="h-3 w-16 rounded-pill" />
          {signedOut ? null : (
            <Skeleton
              kind="line"
              className="ms-auto h-11 w-[152px] rounded-pill"
            />
          )}
        </div>
        {signedOut ? null : (
          <>
            <div className="ms-2 flex h-9 items-center px-3">
              <Skeleton kind="line" className="h-3 w-24 rounded-pill" />
            </div>
            <div className="mb-2 ms-2 flex h-9 items-center px-3">
              <Skeleton kind="line" className="h-3 w-36 rounded-pill" />
            </div>
          </>
        )}
        <div className="flex flex-col gap-2 px-card">
          <Skeleton kind="line" className="h-3 w-full" />
          <Skeleton kind="line" className="h-3 w-2/3" />
        </div>
        <div className="px-card pb-6 pt-2">
          <Skeleton kind="line" className="h-2.5 w-16 rounded-pill" />
        </div>
        <div className="hidden md:block">
          <h2 className="py-2 text-center font-display text-body-lg font-medium leading-[22px] text-text">
            {t("Comments")}
          </h2>
          <CommentsSkeleton />
        </div>
      </div>
      {!signedOut ? (
        <div
          className={clsx(
            "hidden flex-col gap-2 px-4 pb-4 pt-2 lg:flex",
            PLACE[v].foot,
          )}
        >
          <Skeleton kind="line" className="h-[50px] w-full rounded-pill" />
          <Skeleton kind="line" className="h-12 w-full rounded-pill" />
        </div>
      ) : null}
    </div>
  );
}

/** The grid the three layouts share; children place themselves on it. */
function layoutClasses(variant: PostDetailVariant, signedOut: boolean): string {
  if (variant === "dialog") {
    // One column on a tablet (744 to 1023): the picture the dialog's width,
    // the thread under it; from 1024 the picture beside a 420 thread.
    return "grid min-h-0 grid-cols-1 lg:h-full lg:grid-cols-[minmax(0,1fr)_420px] lg:grid-rows-[auto_auto_minmax(0,1fr)_auto]";
  }
  if (signedOut) {
    return "mx-auto grid w-full max-w-[1080px] grid-cols-1 gap-y-0 pb-10 min-[1024px]:max-[1263px]:grid-cols-[minmax(0,540px)_minmax(0,1fr)] min-[1024px]:max-[1263px]:px-8 min-[1024px]:grid-rows-[auto_auto_auto_1fr] min-[1264px]:max-w-[1100px] min-[1264px]:grid-cols-[660px_420px] min-[1264px]:pe-0 min-[1264px]:ps-5";
  }
  // One column to 1023 (the body takes the room left, the composer rests at
  // its foot); from 1024 the picture beside the thread, centred with equal
  // margins.
  return "grid min-h-[calc(100vh-6rem)] grid-cols-1 grid-rows-[auto_auto_auto_1fr] lg:mx-auto lg:h-screen lg:min-h-0 lg:max-w-[1296px] lg:grid-cols-[minmax(0,1fr)_minmax(0,1fr)] lg:grid-rows-[auto_auto_minmax(0,1fr)_auto] lg:gap-x-8 lg:px-10 xl:grid-cols-[579px_minmax(0,1fr)] xl:px-12";
}

export function PostDetailView({
  postId,
  variant = "dialog",
  signedOut = false,
  onSignInRequired,
  onClose,
  onBack,
  onRequest,
  onOverflow,
}: PostDetailViewProps) {
  const t = useT();
  const detail = usePost(postId);
  const { account } = useAuth();
  const { showToast } = useToasts();
  const wide = useMediaQuery("(min-width: 744px)");
  // From 1024 the reactions and composer are one solid block at the panel's
  // foot and the thread ends at its top edge; under it they dock to the scroller.
  const split = useMediaQuery("(min-width: 1024px)");
  const viewerCurrency = useViewerCurrency(!signedOut);
  const rates = useFxRates();
  const me: CommentAuthorSeed | null = account
    ? {
        id: account.id,
        username: account.username,
        avatar_url: account.avatar_url,
      }
    : null;
  const thread = useReelComments(postId, me, (_id, delta) =>
    detail.bumpComments(delta),
  );
  const [draft, setDraft] = useState("");
  const [replyTo, setReplyTo] = useState<{
    id: string;
    username: string;
  } | null>(null);
  const [sheetOpen, setSheetOpen] = useState(false);
  const [shareOpen, setShareOpen] = useState(false);
  const chat = useCreateConversation();
  const router = useRouter();
  const inputRef = useRef<HTMLTextAreaElement>(null);
  const { post } = detail;

  if (detail.loading) {
    return (
      <PostSkeleton
        variant={variant}
        signedOut={signedOut}
        onBack={onBack}
        onClose={onClose}
      />
    );
  }
  if (detail.notFound) {
    return (
      <div
        className={
          signedOut
            ? "grid min-h-[60svh] place-items-center"
            : "grid min-h-80 place-items-center"
        }
      >
        <EmptyState
          context="feed"
          icon={Lock}
          title={t("This post isn’t available")}
          line={t("It may have been removed or made private.")}
          ctaLabel={t("Back to Home")}
          onCta={() => {
            onClose?.();
            router.push("/dashboard");
          }}
        />
      </div>
    );
  }
  if (detail.error || !post) {
    return (
      <div className="grid min-h-80 place-items-center">
        <ErrorState
          title={t("This post isn’t available")}
          body={t("It may have been removed, or the connection dropped.")}
          onRetry={detail.retry}
        />
      </div>
    );
  }

  const name = post.designer.display_name;
  const authorHref = `/dashboard/${post.designer.username}`;
  const subline = [post.designer.city, "Made to Measure"]
    .filter(Boolean)
    .join(" · ");
  const approx =
    post.base_price_cents !== null
      ? approxIn(post.base_price_cents, post.currency, viewerCurrency, rates)
      : null;

  const sendComment = async () => {
    const text = draft.trim();
    if (!text || text.length > COMMENT_MAX) return;
    const parent = replyTo?.id ?? null;
    setDraft("");
    setReplyTo(null);
    const ok = await thread.send(text, parent);
    if (!ok) setDraft(text);
  };

  /** Set when a signed-out visitor acts: the action leads to sign in. */
  const gate = signedOut ? onSignInRequired : undefined;

  const startReply = (c: { id: string; author: { username: string } }) => {
    if (gate) return gate();
    setReplyTo({ id: c.id, username: c.author.username });
    setDraft((d) => (d.trim() ? d : `@${c.author.username} `));
    if (!wide) setSheetOpen(true);
    setTimeout(() => {
      const input = inputRef.current;
      if (!input) return;
      input.focus();
      input.setSelectionRange(input.value.length, input.value.length);
    }, 50);
  };

  const openComments = () => {
    if (!wide) return setSheetOpen(true);
    document
      .getElementById("post-comments-title")
      ?.scrollIntoView?.({ block: "start", behavior: "smooth" });
    inputRef.current?.focus({ preventScroll: true });
  };

  const guard = (message: string, action: () => Promise<unknown>) =>
    action().catch(() => showToast({ kind: "error", message }));

  const copyLink = async () => {
    try {
      await copyText(`${window.location.origin}/p/${post.id}`);
    } catch {
      // clipboard unavailable
    }
    showToast({ kind: "neutral", message: N_("Link copied") });
    if (!signedOut) void detail.share().catch(() => undefined);
  };

  // Message Designer (C80): opens the chat with the designer, this look attached.
  const messageDesigner = async () => {
    const conversation = await chat.openWith(post.designer.username, {
      kind: "shared_post",
      shared_ref: { type: "post", id: post.id },
    });
    if (conversation) router.push(`/dashboard/messages/${conversation.id}`);
    else showToast({ kind: "error", message: N_("Couldn't open the chat") });
  };

  const composer = (docked: boolean) => (
    <Composer
      variant="comment"
      placement={docked ? "sticky" : "inline"}
      className={docked ? "mt-auto" : undefined}
      value={draft}
      onValueChange={setDraft}
      onSend={() => void sendComment()}
      maxLength={COMMENT_MAX}
      label={t("Add a comment")}
      placeholder={t("Add a comment…")}
      sendLabel={t("Post comment")}
      replyingTo={replyTo ? { name: `@${replyTo.username}` } : null}
      onCancelReply={() => setReplyTo(null)}
      error={
        thread.sendFailed
          ? t("Couldn’t post your comment. Try again.")
          : undefined
      }
      leading={
        me?.avatar_url ? (
          <Avatar size={32} name={me.username} src={me.avatar_url} />
        ) : (
          <span className="grid size-8 shrink-0 place-items-center rounded-pill border border-border bg-raised text-text-2">
            <User size={16} aria-hidden />
          </span>
        )
      }
      reactions={QUICK_REACTIONS}
      inputRef={inputRef}
    />
  );

  const list = (
    <CommentList
      status={thread.status}
      threads={thread.threads}
      empty={thread.empty}
      posting={thread.posting}
      designerUsername={post.designer.username}
      viewerUsername={account?.username ?? null}
      hasMore={thread.hasMore}
      loadingMore={thread.loadingMore}
      loadMoreFailed={thread.loadMoreFailed}
      onLike={gate ? () => gate() : thread.toggleLike}
      onReply={startReply}
      onDelete={gate ? undefined : (id) => void thread.remove(id)}
      onRetry={thread.retry}
      onLoadMore={thread.loadMore}
    />
  );

  const signedOutBlock: ReactNode = signedOut ? (
    <div className="flex flex-col gap-3 px-card pb-4 pt-6 lg:col-start-2 lg:row-start-1 lg:pt-11">
      <p className="text-body text-text-2">
        {t("Sign in to request this outfit made to your measurements.")}
      </p>
      <Link
        href="/signin"
        className="grid h-11 cursor-pointer place-items-center rounded-pill bg-accent text-body font-semibold text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100 motion-reduce:transition-none"
      >
        {t("Sign In to Request")}
      </Link>
    </div>
  ) : null;

  return (
    <article
      data-testid="post-detail"
      data-variant={variant}
      className={layoutClasses(variant, signedOut)}
    >
      {variant === "dialog" ? (
        <>
          <PageBar onBack={onClose} className="md:hidden" />
          <DialogBar
            onClose={onClose}
            className={clsx("hidden md:flex", PLACE.dialog.bar)}
          />
        </>
      ) : signedOut ? (
        signedOutBlock
      ) : (
        <PageBar onBack={onBack} className={PLACE.page.bar} />
      )}

      <header
        className={clsx(
          "flex items-center gap-3 py-2 ps-page pe-2",
          PLACE[variant].head,
        )}
      >
        <Link
          href={authorHref}
          data-testid="detail-author-link"
          className="flex min-w-0 flex-1 items-center gap-3"
        >
          <span className="grid size-9 shrink-0 place-items-center">
            <Avatar
              size={32}
              ring="gradient"
              name={name}
              src={post.designer.avatar_url}
            />
          </span>
          <span className="flex min-w-0 flex-col">
            <span className="truncate font-display text-body font-semibold text-text">
              {name}
            </span>
            <span className="truncate text-micro text-text-2">{subline}</span>
          </span>
        </Link>
        {onOverflow ? (
          <Pressable
            type="button"
            aria-label={t("More options")}
            onClick={(event) => onOverflow(post, event.currentTarget)}
            className={ICON_BTN}
          >
            <MenuGlyph />
          </Pressable>
        ) : null}
      </header>

      <MediaPane
        post={post}
        variant={variant}
        capped={!signedOut}
        className={clsx(
          PLACE[variant].media,
          variant === "page" && !signedOut && "lg:flex lg:items-center",
          // the picture sits on the middle of its pane, never top-pinned
          // over an empty band
          variant === "dialog" &&
            "lg:flex lg:items-center lg:self-stretch lg:border-e lg:border-border lg:bg-raised",
        )}
      />

      <div
        className={clsx(
          "flex min-h-0 flex-col",
          variant === "dialog"
            ? clsx(PLACE.dialog.body, "lg:overflow-y-auto")
            : signedOut
              ? "lg:col-start-2 lg:row-start-3"
              : clsx(PLACE.page.body, "lg:overflow-y-auto"),
        )}
      >
        <ActionRow
          liked={post.liked}
          saved={post.saved}
          reposted={post.reposted ?? false}
          likeCount={post.like_count}
          commentCount={post.comment_count}
          repostCount={post.repost_count ?? 0}
          shareCount={post.share_count ?? 0}
          onToggleLike={() =>
            gate
              ? gate()
              : void guard("Couldn't like the post", detail.toggleLike)
          }
          onToggleSave={() => {
            if (gate) return gate();
            const wasSaved = post.saved;
            void guard("Couldn't save the post", () =>
              detail.toggleSave().then(() => {
                if (!wasSaved) {
                  maybeFirstSaveToast(showToast, account?.username ?? null);
                }
              }),
            );
          }}
          onToggleRepost={() =>
            gate ? gate() : void guard("Couldn't repost", detail.toggleRepost)
          }
          onComment={openComments}
          onShare={() => (signedOut ? void copyLink() : setShareOpen(true))}
          className="px-2.5"
        />

        <div className="flex flex-wrap items-center gap-x-3 gap-y-2 px-card pb-3 pt-2">
          <span className="tnum font-display text-body-lg font-semibold text-text">
            {post.base_price_cents !== null
              ? formatMoney(post.base_price_cents, post.currency)
              : t("Quote on request")}
          </span>
          {approx ? (
            <span className="text-micro text-text-2">{approx}</span>
          ) : null}
          {post.fits_you ? (
            <span
              data-testid="fits-badge"
              className="flex items-center gap-1.5 rounded-pill bg-fits-tint px-3 py-1 text-micro font-semibold text-fits"
            >
              <Check size={14} aria-hidden />

              {t("Fits You")}
            </span>
          ) : null}
          {post.try_on_ready && !signedOut ? (
            <ButtonLink
              kind="secondary"
              size="sm"
              href={`/dashboard/try-on/${post.id}`}
              data-testid="detail-try-on"
              className="ms-auto gap-1.5"
            >
              <Shirt size={14} aria-hidden />

              {tNow("Try On")}
            </ButtonLink>
          ) : null}
          {!signedOut && post.designer.username === account?.username ? (
            <ButtonLink
              kind="secondary"
              href={`/dashboard/ads/boost?post=${post.id}`}
              data-testid="detail-boost-cta"
              className={clsx(
                "max-md:w-full",
                !post.try_on_ready && "md:ms-auto",
              )}
            >
              {t("Boost Post")}
            </ButtonLink>
          ) : null}
          {onRequest &&
          !signedOut &&
          post.designer.username !== account?.username ? (
            <Button
              kind="primary"
              type="button"
              data-testid="detail-request-cta"
              onClick={() => onRequest(post)}
              className={clsx(
                "max-md:w-full",
                !post.try_on_ready && "md:ms-auto",
              )}
            >
              {t("Request This Outfit")}
            </Button>
          ) : null}
        </div>

        {signedOut ? null : (
          <ReviewsLink
            scope={{ kind: "post", id: post.id }}
            designerName={post.designer.username}
            className="ms-2 w-fit"
          />
        )}

        {signedOut || post.designer.username === account?.username ? null : (
          <Pressable
            type="button"
            data-testid="message-designer"
            disabled={chat.status === "working"}
            onClick={() => void messageDesigner()}
            className="mb-2 ms-2 flex h-9 w-fit cursor-pointer items-center gap-2 rounded-pill px-3 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
          >
            <Send size={18} aria-hidden />

            {t("Message Designer")}
          </Pressable>
        )}

        <CaptionBlock name={name} href={authorHref} caption={post.caption} />

        <ModelChips
          models={post.model_tags}
          postId={post.id}
          viewerUsername={account?.username ?? null}
          className="px-card pt-2"
        />

        {post.comment_count > 0 && !wide ? (
          <div className="flex min-h-11 items-center px-card">
            <Pressable
              type="button"
              onClick={openComments}
              className="cursor-pointer text-micro text-text-2 hover:text-text"
            >
              {t("View all")} {post.comment_count} {t("comments")}
            </Pressable>
          </div>
        ) : null}
        <div className="px-card pb-6">
          <time
            dateTime={post.created_at}
            suppressHydrationWarning
            className="text-micro text-text-2"
          >
            {formatAgoLong(post.created_at)}
          </time>
        </div>

        {wide ? list : null}
        {wide && !split && !signedOut ? composer(true) : null}
      </div>
      {split && !signedOut ? (
        <div
          className={clsx(
            "flow-root",
            PLACE[variant].foot,
            variant === "dialog" ? "bg-bg-elev" : "bg-bg",
          )}
        >
          {composer(false)}
        </div>
      ) : null}
      {wide && signedOut ? (
        <div
          className={clsx(
            "px-card py-3 text-caption text-text-2",
            PLACE[variant].foot,
          )}
        >
          <Link href="/signin" className="font-semibold text-accent-text">
            {t("Sign in")}
          </Link>{" "}
          {t("to comment, like or request this outfit.")}
        </div>
      ) : null}

      {!wide ? (
        <Sheet
          open={sheetOpen}
          onOpenChange={setSheetOpen}
          title={t("Comments")}
        >
          <div className="-mx-4 -mb-4 flex max-h-[60vh] flex-col">
            <div className="min-h-0 flex-1 overflow-y-auto">{list}</div>
            {signedOut ? null : composer(false)}
          </div>
        </Sheet>
      ) : null}
      {signedOut ? null : (
        <ShareSheet
          post={shareOpen ? post : null}
          onOpenChange={setShareOpen}
          onCopied={() => void detail.share().catch(() => undefined)}
        />
      )}
    </article>
  );
}

function CaptionBlock({
  name,
  href,
  caption,
}: {
  name: string;
  href: string;
  caption: string;
}) {
  const t = useT();
  const [open, setOpen] = useState(false);
  return (
    <p className={clsx("px-card text-body text-text", !open && "line-clamp-2")}>
      <Link href={href}>{name}</Link> {caption}
      {!open && caption.length > 80 ? (
        <>
          {" "}
          <Pressable
            type="button"
            onClick={() => setOpen(true)}
            className="cursor-pointer text-text-2"
          >
            {t("more")}
          </Pressable>
        </>
      ) : null}
    </p>
  );
}
