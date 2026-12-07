"use client";

// NotificationRow — design.md §8.2b: kind like / follow / comment / quote /
// status-change / payout · state unread / read / selected (the post open in
// the pane beside the list) · trailing: post thumb / Follow button / none.
// The whole row hovers and presses; the opener button carries the focus ring.
import clsx from "clsx";
import Image from "next/image";
import type { Notification } from "@/models";
import { formatAgo } from "@/lib/format";
import { Avatar } from "./Avatar";
import { Button } from "./Button";

export interface NotificationRowProps {
  notification: Notification;
  onOpen?: () => void;
  /** follow-kind rows render the Follow trailing action (MI-7). */
  onFollowBack?: () => void;
  /** The row whose post is open beside the list. */
  selected?: boolean;
  className?: string;
}

export function NotificationRow({
  notification,
  onOpen,
  onFollowBack,
  selected = false,
  className,
}: NotificationRowProps) {
  const unread = notification.read_at === null;
  return (
    <div
      data-kind={notification.kind}
      data-unread={unread || undefined}
      data-selected={selected || undefined}
      className={clsx(
        "flex w-full items-center gap-3 rounded-card px-4 py-3",
        "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
        selected ? "bg-accent-tint" : unread && "bg-accent-start/5",
        className,
      )}
    >
      <button
        type="button"
        onClick={onOpen}
        aria-current={selected ? "true" : undefined}
        className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 rounded-card text-left"
      >
        {unread ? (
          <span
            data-testid="unread-dot"
            className="size-2 shrink-0 rounded-pill bg-accent-gradient"
          />
        ) : (
          <span className="size-2 shrink-0" />
        )}
        {notification.actor ? (
          <Avatar
            size={44}
            name={notification.actor.username}
            src={notification.actor.avatar_url}
          />
        ) : null}
        <span className="min-w-0 flex-1">
          {/* Figma master (92:1208): the actor name is semibold, the action
              copy stays regular in both read states. */}
          <span className="block text-body text-text">
            {notification.actor ? (
              <span className="font-semibold">
                {notification.actor.username}{" "}
              </span>
            ) : null}
            {notification.actor &&
            notification.text.startsWith(notification.actor.username)
              ? notification.text.slice(notification.actor.username.length + 1)
              : notification.text}
          </span>
          <time
            dateTime={notification.created_at}
            className="text-micro text-text-2"
          >
            {formatAgo(notification.created_at)}
          </time>
        </span>
      </button>
      {notification.kind === "follow" && onFollowBack ? (
        <Button kind="gradient-primary" size="sm" onClick={onFollowBack}>
          Follow Back
        </Button>
      ) : notification.thumb_url ? (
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
    </div>
  );
}
