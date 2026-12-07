"use client";

// NotificationRow — design.md §8.2b: kind like / follow / comment / quote /
// status-change / payout · state unread / read / selected (the post open in
// the pane beside the list) · trailing: post thumb / Follow button / none.
// The whole row hovers and presses; the opener button carries the focus ring
// and holds the thumb, so every part of the row but Follow Back opens it.
// Follow Back is the outlined button of the Figma Notifications masters. An
// unread row carries the dot only, no tint, as the masters draw it; the
// selected row is tinted.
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
  const followBack = notification.kind === "follow" && onFollowBack;
  return (
    <div
      data-kind={notification.kind}
      data-unread={unread || undefined}
      data-selected={selected || undefined}
      className={clsx(
        "relative flex w-full items-center gap-3 rounded-card px-4 py-3",
        "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
        selected && "bg-accent-tint",
        className,
      )}
    >
      <button
        type="button"
        onClick={onOpen}
        aria-current={selected ? "true" : undefined}
        className="flex min-w-0 flex-1 cursor-pointer items-center gap-3 rounded-card text-left"
      >
        {/* the dot sits in the row's left inset, so the avatar lines up
            with the section heads and the page title (Figma 958:24881) */}
        {unread ? (
          <span
            data-testid="unread-dot"
            className="absolute left-1 top-1/2 size-2 -translate-y-1/2 rounded-pill bg-accent-gradient"
          />
        ) : null}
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
        {/* the thumb opens the row too: no dead corner on a row that hovers */}
        {!followBack && notification.thumb_url ? (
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
      </button>
      {followBack ? (
        <Button kind="quiet" size="sm" onClick={onFollowBack}>
          Follow Back
        </Button>
      ) : null}
    </div>
  );
}
