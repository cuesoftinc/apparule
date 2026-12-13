"use client";

// Conversation Row — Figma 278:2451: 72 px row, 56 px lead (one photo for a
// direct chat, two stacked for a group, the look with an order mark for an
// order thread), name with an Order or Request tag, a one-line preview that
// reads strong while unread, the age, and an 8 px unread dot. The selected
// row takes the accent tint. Order rows open the order's thread.
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import { ShoppingBag } from "@/components/icons";
import type { InboxItem } from "@/models";
import { Face, UnreadDot, formatInboxAge } from "./parts";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export function inboxHref(item: InboxItem): string {
  return item.kind === "order"
    ? `/dashboard/orders/${item.id}/thread`
    : `/dashboard/messages/${item.id}`;
}

function Lead({ item }: { item: InboxItem }) {
  if (item.kind === "order") {
    const thumb = item.order?.thumb_url ?? item.avatar_url ?? null;
    return (
      <span data-lead="order" className="relative size-14 shrink-0">
        <span className="absolute inset-0 overflow-hidden rounded-card bg-border">
          {thumb ? (
            <Image
              src={thumb}
              alt=""
              width={56}
              height={56}
              style={{ width: 56, height: 56 }}
              className="size-full object-cover"
            />
          ) : null}
        </span>
        <span
          aria-hidden="true"
          className="absolute start-[34px] top-[34px] grid size-[22px] place-items-center rounded-pill border-2 border-bg bg-accent text-on-accent"
        >
          <ShoppingBag size={12} />
        </span>
      </span>
    );
  }
  const people = item.participants ?? [];
  if (item.kind === "group" && people.length >= 2) {
    return (
      <span data-lead="group" className="relative size-14 shrink-0">
        <span className="absolute start-0 top-0">
          <Face
            src={people[0]!.avatar_url}
            name={people[0]!.display_name}
            size={38}
          />
        </span>
        <span className="absolute start-[18px] top-[18px]">
          <Face
            src={people[1]!.avatar_url}
            name={people[1]!.display_name}
            size={38}
            ringed
          />
        </span>
      </span>
    );
  }
  return (
    <Face
      src={people[0]?.avatar_url ?? item.avatar_url}
      name={item.title}
      size={56}
    />
  );
}

export interface ConversationRowProps {
  item: InboxItem;
  selected?: boolean;
  /** The row is in the Requests folder: it carries the Request tag. */
  request?: boolean;
  now?: Date;
}

export function ConversationRow({
  item,
  selected = false,
  request = false,
  now,
}: ConversationRowProps) {
  const t = useT();
  const unread = item.unread > 0;
  const tag =
    item.kind === "order" ? tNow("Order") : request ? tNow("Request") : null;
  return (
    <Link
      href={inboxHref(item)}
      aria-current={selected ? "page" : undefined}
      data-kind={item.kind}
      data-unread={unread || undefined}
      data-selected={selected || undefined}
      className={clsx(
        "flex h-[72px] w-full items-center gap-3 rounded-card px-page py-2 text-start md:px-8 min-[880px]:px-page",
        "transition-colors duration-120 ease-standard motion-reduce:transition-none",
        selected ? "bg-accent-tint" : "hover:bg-hover active:bg-pressed",
      )}
    >
      <Lead item={item} />
      <span className="flex min-w-0 flex-1 flex-col gap-0.5">
        <span className="flex items-center gap-1.5">
          <span className="truncate text-body font-semibold text-text">
            {item.title}
          </span>
          {tag ? (
            <span className="shrink-0 text-micro text-text-2">{tag}</span>
          ) : null}
          {unread ? (
            <>
              <UnreadDot className="ms-auto" />
              <span className="sr-only">{t("Unread")}</span>
            </>
          ) : null}
        </span>
        <span className="flex items-center gap-1.5">
          <span
            className={clsx(
              "min-w-0 flex-1 truncate",
              unread
                ? "text-body font-semibold text-text"
                : "text-body text-text-2",
            )}
          >
            {item.last_message?.preview ?? ""}
          </span>
          {item.last_message ? (
            <time
              dateTime={item.last_message.at}
              className="shrink-0 text-micro text-text-2"
            >
              {formatInboxAge(item.last_message.at, now)}
            </time>
          ) : null}
        </span>
      </span>
    </Link>
  );
}

/** The Loading row: lead disc, two lines, the age. */
export function ConversationRowSkeleton() {
  return (
    <div
      aria-hidden="true"
      data-testid="conversation-skeleton"
      className="flex h-[72px] w-full items-center gap-3 px-page py-2 md:px-8 min-[880px]:px-page"
    >
      <span className="size-14 shrink-0 rounded-pill bg-border" />
      <span className="flex min-w-0 flex-1 flex-col gap-2">
        <span className="h-2.5 w-[88px] rounded-pill bg-border" />
        <span className="h-2.5 w-[64px] rounded-pill bg-border" />
      </span>
      <span className="h-2.5 w-3.5 rounded-pill bg-border" />
    </div>
  );
}
