"use client";

// NotificationRow — design.md §8.2b: kind like / follow / comment / quote /
// status-change / payout / the parent approval notices / report decision ·
// state unread / read / selected (the post open in the pane beside the list) ·
// trailing: post thumb / Follow Back button / the notice's icon / none.
// The whole row hovers and presses; the opener button carries the focus ring
// and holds the thumb and the notice's icon, so every part of the row but
// Follow Back opens it. Follow Back is the outlined button of the Figma
// Notifications masters. An unread row carries the dot only, no tint, as the
// masters draw it; the selected row is tinted.
import { Pressable } from "./Pressable";
import clsx from "clsx";
import Image from "next/image";
import {
  CircleAlert,
  Clock,
  ShieldCheck,
  X,
  type IconComponent,
} from "@/components/icons";
import type { Notification } from "@/models";
import { formatAgo } from "@/lib/format";
import { Avatar } from "./Avatar";
import { Button } from "./Button";
import { IconButton } from "./IconButton";
import { useT } from "@/i18n/I18nProvider";
import { Bone } from "./Skeleton";

/** The trailing icon of a parent approval notice. */
const NOTICE_ICON: Partial<Record<Notification["kind"], IconComponent>> = {
  parent_consent_approved: ShieldCheck,
  parent_consent_declined: CircleAlert,
  parent_consent_expired: Clock,
};

/** The sender as a reader sees them: the display name, the handle only when there is none. */
export function actorName(actor: Notification["actor"]): string | null {
  return actor ? actor.display_name || actor.username : null;
}

export interface NotificationRowProps {
  notification: Notification;
  /** Opens the row's subject; without it the row is plain content, no button. */
  onOpen?: () => void;
  /** follow-kind rows render the Follow Back trailing action (MI-7). */
  onFollowBack?: () => void;
  /** Clears the row (the activity sheet's dismiss); without it the row has no clear control. */
  onDismiss?: () => void;
  /** The row whose post is open beside the list. */
  selected?: boolean;
  className?: string;
}

export function NotificationRow({
  notification,
  onOpen,
  onFollowBack,
  onDismiss,
  selected = false,
  className,
}: NotificationRowProps) {
  const t = useT();
  const unread = notification.read_at === null;
  const followBack = notification.kind === "follow" && onFollowBack;
  const bodyClass = clsx(
    "flex min-w-0 flex-1 items-center gap-3 rounded-card text-start",
    onOpen && "cursor-pointer",
  );
  const body = (
    <RowBody notification={notification} unread={unread} thumb={!followBack} />
  );
  return (
    <div
      data-kind={notification.kind}
      data-unread={unread || undefined}
      data-selected={selected || undefined}
      className={clsx(
        "relative flex w-full items-center gap-3 rounded-card px-page py-3",
        selected && "bg-accent-tint",
        onOpen &&
          "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
        className,
      )}
    >
      {onOpen ? (
        <Pressable
          type="button"
          onClick={onOpen}
          aria-current={selected ? "true" : undefined}
          className={bodyClass}
        >
          {body}
        </Pressable>
      ) : (
        <div className={bodyClass}>{body}</div>
      )}
      {followBack ? (
        <Button kind="secondary" size="sm" onClick={onFollowBack}>
          {t("Follow Back")}
        </Button>
      ) : null}
      {onDismiss ? (
        <IconButton
          size="sm"
          tone="muted"
          aria-label={t("Clear notification")}
          onClick={onDismiss}
        >
          <X size={20} aria-hidden />
        </IconButton>
      ) : null}
    </div>
  );
}

/** The dot, the sender, the sentence with its age, and the trailing thumb or notice icon. */
function RowBody({
  notification,
  unread,
  thumb,
}: {
  notification: Notification;
  unread: boolean;
  /** The post thumb or notice icon (not on a follow row with Follow Back). */
  thumb: boolean;
}) {
  const NoticeIcon = NOTICE_ICON[notification.kind];
  return (
    <>
      {notification.actor || NoticeIcon ? (
        <span className="relative shrink-0">
          <Avatar
            size={44}
            name={actorName(notification.actor) ?? "Apparule"}
            src={notification.actor?.avatar_url ?? null}
          />
          {unread ? (
            <span
              data-testid="unread-dot"
              className="absolute -end-0.5 -top-0.5 size-3 rounded-pill border-2 border-bg bg-accent-gradient"
            />
          ) : null}
        </span>
      ) : unread ? (
        <span
          data-testid="unread-dot"
          className="size-2 shrink-0 rounded-pill bg-accent-gradient"
        />
      ) : null}
      <span className="min-w-0 flex-1">
        {/* Figma master (92:1208): the actor name is semibold, the action
          copy stays regular in both read states. */}
        <span className="block text-body text-text">
          {notification.actor ? (
            <span className="font-semibold">
              {actorName(notification.actor)}{" "}
            </span>
          ) : null}
          {notification.actor &&
          notification.text.startsWith(actorName(notification.actor) ?? "")
            ? notification.text.slice(
                (actorName(notification.actor) ?? "").length + 1,
              )
            : notification.text}
        </span>
        {notification.kind === "terms_update" && notification.params?.body ? (
          <span className="block text-caption text-text-2">
            {notification.params.body}{" "}
            <span className="font-semibold text-link">
              {notification.params.link}
            </span>
          </span>
        ) : null}
        <time
          dateTime={notification.created_at}
          className="text-micro text-text-2"
        >
          {formatAgo(notification.created_at)}
        </time>
      </span>
      {/* the thumb opens the row too: no dead corner on a row that hovers */}
      {thumb && NoticeIcon ? (
        <NoticeIcon
          size={24}
          aria-hidden
          data-testid="notice-icon"
          className="shrink-0 text-text-2"
        />
      ) : thumb && notification.thumb_url ? (
        <span className="relative size-11 shrink-0 overflow-hidden rounded-card bg-border/40">
          <Image
            src={notification.thumb_url}
            alt=""
            fill
            sizes="44px"
            className="object-cover"
          />
        </span>
      ) : null}
    </>
  );
}

/** A loading row at the loaded row's 72 px pitch: the 44 px avatar, the sentence and age lines, the 44 px thumb and the clear control. */
export function NotificationRowSkeleton() {
  return (
    <div
      aria-hidden="true"
      data-testid="notification-row-skeleton"
      className="flex h-[72px] w-full items-center gap-3 px-page"
    >
      <Bone className="size-11 shrink-0 rounded-pill" />
      <div className="flex min-w-0 flex-1 flex-col gap-2">
        <Bone className="h-3 w-[260px] max-w-full rounded-pill" />
        <Bone className="h-2.5 w-10 rounded-pill" />
      </div>
      <Bone className="size-11 shrink-0 rounded-card" />
      <Bone className="size-8 shrink-0 rounded-pill" />
    </div>
  );
}
