"use client";

// Order thread (Figma Web 06 · Order Thread): the conversation about one
// order, in the open pane. Header with the counterparty and the order number
// plus a menu; the outfit summary, day separators, bubbles, the order card
// and the status notes between them; the composer at the foot. From 744 the
// pane is exactly the room the page leaves (the viewport less the page's
// top and bottom margins on its own route, the frame's pane slot from 880):
// the messages scroll inside it and the composer rests at its foot, never
// over a message. The header is the pane's own: the arrow back to the order
// (a drill-in, at every width, its glyph on the content edge), then the
// counterparty, with no phone divider.
import clsx from "clsx";
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import { ButtonLink } from "@/components/ui/Button";
import { IconButton } from "@/components/ui/IconButton";
import { Fragment, useLayoutEffect, useMemo, useRef, useState } from "react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { format, isToday } from "date-fns";
import { ChevronLeft, MessageSquare, Ellipsis } from "@/components/icons";
import type { CommissionRequest, OrderEvent } from "@/models";
import { formatMoney } from "@/lib/format";
import { useOrder } from "@/controllers/use-orders";
import { useBlockedAccounts } from "@/controllers/use-moderation";
import { useThread, type OutgoingMessage } from "@/controllers/use-thread";
import { quoteFor } from "@/lib/thread-quote";
import { slowDownMessage } from "@/lib/slow-down";
import { useToasts } from "../toast-context";
import { Avatar } from "@/components/ui/Avatar";
import { EmptyState } from "@/components/ui/EmptyState";
import { MenuItem, Popover } from "@/components/ui/Popover";
import { RequestCard } from "@/components/ui/RequestCard";
import { StatusPill } from "@/components/ui/StatusPill";
import { ThreadBubble } from "@/components/ui/ThreadBubble";
import { Composer } from "@/components/ui/Composer";
import { OrderPaneNoAccess, OrderPaneNotFound } from "./OrderPane";
import { Bone } from "@/components/ui/Skeleton";
import { CardBone } from "./OrdersSkeletons";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { TrackingTimeline, TrackingTimelineSkeleton } from "./TrackingTimeline";
import { useViewerRole } from "./order-pane-data";
import { canOpenDispute } from "./orders-copy";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

const EVENT_NOTE: Record<string, string> = {
  quoted: N_("Quote sent"),
  paid: N_("Payment received"),
  in_progress: N_("Work started"),
  shipped: N_("Order shipped"),
  delivered: N_("Delivery confirmed"),
  disputed: N_("Dispute opened"),
  refunded: N_("Refund issued"),
  declined: N_("Request declined"),
  cancelled: N_("Request cancelled"),
};

type Item =
  | { type: "message"; at: string; message: OutgoingMessage }
  | { type: "note"; at: string; event: OrderEvent };

function dayLabel(iso: string): string {
  const date = new Date(iso);
  return isToday(date) ? tNow("Today") : format(date, "EEE, MMM d");
}

function Pill({ children }: { children: string }) {
  return (
    <p className="mx-auto w-fit rounded-pill bg-raised px-3 py-1 text-micro text-text-2">
      {children}
    </p>
  );
}

function ThreadRowsSkeleton() {
  return (
    <div aria-hidden="true" className="flex flex-col gap-4 pt-4">
      <Bone className="h-12 w-[55%] rounded-2xl" />
      <Bone className="h-10 w-[40%] self-end rounded-2xl" />
    </div>
  );
}

function ThreadSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      className="flex flex-col gap-3"
    >
      <Bone className="h-6 w-20 self-center rounded-pill" />
      <div className="flex items-end gap-2">
        <Bone className="size-8 shrink-0 rounded-pill" />
        <Bone className="h-12 w-[40%] rounded-2xl" />
      </div>
      <Bone className="h-10 w-[40%] self-end rounded-2xl" />
    </div>
  );
}

export function OrderThreadPane({ orderId }: { orderId: string }) {
  const t = useT();
  const { barProps } = useHideOnScroll({ below: 744 });
  const router = useRouter();
  const { showToast } = useToasts();
  const detail = useOrder(orderId);
  const order = detail.order;
  const { role, viewerPartyId, counterparty } = useViewerRole(order);
  const thread = useThread(orderId, viewerPartyId, (error) => {
    const message = slowDownMessage(error, "messages");
    if (message) showToast({ kind: "error", message });
  });
  const blocks = useBlockedAccounts();
  // The pair the viewer blocked: the API refuses a photo on the thread (403),
  // so the composer is drawn closed with the reason, as a blocked chat is.
  const blocked = blocks.accounts.some(
    (b) => counterparty !== "" && b.account.username === counterparty,
  );
  const [replyTarget, setReplyTarget] = useState<OutgoingMessage | null>(null);
  const [photoError, setPhotoError] = useState<string | null>(null);
  const scroller = useRef<HTMLDivElement>(null);

  const items = useMemo<Item[]>(() => {
    if (!order) return [];
    const notes = order.events
      .filter((e) => EVENT_NOTE[e.kind])
      .map<Item>((event) => ({ type: "note", at: event.created_at, event }));
    const messages = thread.messages.map<Item>((message) => ({
      type: "message",
      at: message.created_at,
      message,
    }));
    return [...messages, ...notes].sort(
      (a, b) => new Date(a.at).getTime() - new Date(b.at).getTime(),
    );
  }, [order, thread.messages]);

  // From 744 the messages scroll inside the pane: open on the latest one
  // and follow each new message down.
  const count = items.length + (thread.typing ? 1 : 0);
  useLayoutEffect(() => {
    const el = scroller.current;
    if (el) el.scrollTop = el.scrollHeight;
  }, [count, thread.loading]);

  const toOrder = () => router.push(`/dashboard/orders/${orderId}`);
  if (detail.notFound) {
    return (
      <OrderPaneNotFound
        title={t("Order")}
        onBack={() => router.push("/dashboard/orders")}
      />
    );
  }
  if (detail.noAccess) {
    return (
      <OrderPaneNoAccess
        title={t("Order")}
        onBack={() => router.push("/dashboard/orders")}
      />
    );
  }

  const send = (text: string, photos: File[]) => {
    const body = text.trim();
    if (!body && photos.length === 0) return;
    setPhotoError(null);
    void thread.send(body, photos, replyTarget);
    setReplyTarget(null);
  };

  const jumpTo = (messageId: string) => {
    const el = document.getElementById(`thread-message-${messageId}`);
    el?.scrollIntoView?.({ block: "center", behavior: "smooth" });
  };

  const nameOf = (m: OutgoingMessage) =>
    m.author_id === viewerPartyId ? t("You") : counterparty;

  const lastNote = items.map((i) => i.type).lastIndexOf("note");
  const failed = Boolean(detail.error) || thread.error;
  const empty = !thread.loading && !failed && thread.messages.length === 0;

  return (
    <section
      aria-label={t("Order thread with {name}", {
        name: counterparty || t("the designer"),
      })}
      data-testid="order-thread-pane"
      data-drill-in=""
      className="flex min-w-0 flex-1 flex-col md:h-[calc(100dvh-72px)] md:min-h-0 min-[880px]:h-full"
    >
      <header
        {...barProps}
        data-pane-header=""
        className={clsx(
          PHONE_TOP_BAR,
          "flex h-top-bar shrink-0 items-center gap-2 px-3 md:h-auto md:min-h-10 md:gap-3 md:px-page",
        )}
      >
        <IconButton
          size="md"
          type="button"
          onClick={toOrder}
          aria-label={t("Back to order")}
          className="shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent md:-my-0.5 md:-ms-4.5 md:-me-1.5"
        >
          <ChevronLeft size={24} aria-hidden />
        </IconButton>
        {order ? (
          <Avatar
            size={32}
            name={counterparty}
            src={
              role === "customer"
                ? order.designer.avatar_url
                : order.customer.avatar_url
            }
          />
        ) : (
          <Bone className="size-8 shrink-0 rounded-pill" />
        )}
        {order ? (
          <div className="flex min-w-0 flex-1 flex-col pb-0.5 md:flex-row md:items-baseline md:gap-2 md:pb-0">
            <h2 className="truncate text-body font-semibold leading-5 text-text md:shrink-0 md:font-display md:text-title md:leading-[26px]">
              {counterparty || t("Order thread")}
            </h2>
            <p className="truncate text-micro text-text-2 md:text-body">
              {t("Order")} {order.order_number}
            </p>
          </div>
        ) : (
          <div className="flex min-w-0 flex-1 items-center md:h-[26px]">
            <h2 className="sr-only">{t("Order thread")}</h2>
            <Bone className="h-3.5 w-28 rounded-pill" />
          </div>
        )}
        <Popover
          trigger={
            <IconButton
              size="md"
              type="button"
              aria-label={t("Order options")}
              className="shrink-0 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent md:-my-0.5 md:-me-2.5"
            >
              <Ellipsis size={24} aria-hidden />
            </IconButton>
          }
        >
          <MenuItem label={t("View Order")} onSelect={toOrder} />
          {order && canOpenDispute(order.status) ? (
            <MenuItem
              label={t("Open a Dispute")}
              destructive
              onSelect={() =>
                router.push(`/dashboard/orders/${orderId}/dispute`)
              }
            />
          ) : null}
        </Popover>
      </header>

      <div
        ref={scroller}
        className="flex min-h-0 flex-1 flex-col gap-3 overflow-y-auto px-page py-4"
        data-testid="order-thread"
      >
        {order ? (
          <div className="md:-mx-4">
            <RequestCard
              order={order}
              role={role}
              href={`/dashboard/orders/${orderId}/details`}
              className="max-w-[361px] md:max-w-none"
            />
          </div>
        ) : detail.loading ? (
          <div className="md:-mx-4">
            <CardBone widths={["w-[128px]", "w-[86px]", "w-[56px]"]} />
          </div>
        ) : null}
        {thread.loading || (detail.loading && !order) ? (
          <>
            <ThreadSkeleton />
            {order?.shipping?.tracking_number ? (
              <div className="rounded-2xl bg-raised py-4 md:px-page">
                <TrackingTimelineSkeleton />
              </div>
            ) : null}
          </>
        ) : failed ? (
          <ErrorState
            fill
            title={t("Couldn't load messages")}
            onRetry={() => {
              thread.reload();
              void detail.reload();
            }}
          />
        ) : empty && items.length === 0 ? (
          <EmptyState
            context="profile"
            icon={MessageSquare}
            title={t("No messages yet")}
            line={t(
              "Say hello to {counterparty}. Messages about this order stay here.",
              { counterparty: counterparty },
            )}
            className="flex-1 justify-center"
          />
        ) : (
          <>
            {items.map((item, i) => {
              const previous = items[i - 1];
              const newDay =
                !previous || dayLabel(previous.at) !== dayLabel(item.at);
              return (
                <Fragment
                  key={item.type === "note" ? item.event.id : item.message.id}
                >
                  {newDay ? <Pill>{dayLabel(item.at)}</Pill> : null}
                  {item.type === "message" ? (
                    <div
                      id={`thread-message-${item.message.id}`}
                      className="flex items-end gap-2"
                    >
                      {item.message.author_id !== viewerPartyId && order ? (
                        <Avatar
                          size={32}
                          name={counterparty}
                          src={
                            role === "customer"
                              ? order.designer.avatar_url
                              : order.customer.avatar_url
                          }
                        />
                      ) : null}
                      <ThreadBubble
                        side={
                          item.message.author_id === viewerPartyId
                            ? "sent"
                            : "received"
                        }
                        text={item.message.body}
                        content={item.message.image_url ? "image" : "text"}
                        imageUrl={item.message.image_url ?? undefined}
                        photos={photosOf(item.message)}
                        quote={quoteOf(item.message)}
                        onJumpTo={jumpTo}
                        onReply={() => setReplyTarget(item.message)}
                        timestamp={item.message.created_at}
                        state={
                          item.message.state === "sent"
                            ? undefined
                            : item.message.state
                        }
                        onRetry={
                          item.message.state === "failed"
                            ? () => void thread.retry(item.message)
                            : undefined
                        }
                      />
                    </div>
                  ) : (
                    <>
                      <Pill>{EVENT_NOTE[item.event.kind]!}</Pill>
                      {i === lastNote && order ? (
                        <OrderMessageCard order={order} />
                      ) : null}
                    </>
                  )}
                </Fragment>
              );
            })}
            <PagedFooter
              hasMore={thread.more.hasMore}
              loading={thread.more.loadingMore}
              failed={thread.more.loadMoreFailed}
              onLoadMore={thread.more.loadMore}
              count={thread.messages.length}
              skeleton={<ThreadRowsSkeleton />}
              testId="order-thread-footer"
            />
            {order?.shipping?.tracking_number ? (
              <div className="flex flex-col gap-3 rounded-2xl bg-raised py-4 md:px-page">
                <Pill>{tNow("Tracking")}</Pill>
                <TrackingTimeline shipment={order.shipping} />
              </div>
            ) : null}
            {thread.typing ? (
              <div data-testid="thread-typing">
                <ThreadBubble side="received" content="typing" />
              </div>
            ) : null}
          </>
        )}
      </div>

      <Composer
        placement="sticky"
        label={`${t("Message")} ${counterparty}`}
        onSend={send}
        onPhotoRejected={setPhotoError}
        error={photoError ?? undefined}
        lockedReason={blocked ? t("You can’t message this account") : undefined}
        replyingTo={
          replyTarget
            ? {
                name: nameOf(replyTarget),
                preview: quoteFor(replyTarget).preview,
              }
            : null
        }
        onCancelReply={() => setReplyTarget(null)}
      />
    </section>
  );
}

/** A photo message's pictures, in order. */
function photosOf(
  m: OutgoingMessage,
): { id: string; url: string }[] | undefined {
  if (m.attachments && m.attachments.length > 0) return m.attachments;
  return undefined;
}

/** The quote a reply carries, in the shape the bubble draws. */
function quoteOf(m: OutgoingMessage) {
  const q = m.reply_to;
  if (!q) return null;
  return {
    id: q.id,
    author: q.sender?.display_name ?? null,
    text: q.preview,
    deleted: q.deleted,
  };
}

/** The order card the thread posts at a status change: View Order opens it. */
function OrderMessageCard({ order }: { order: CommissionRequest }) {
  const t = useT();
  const amount = order.quote_cents ?? order.budget_cents;
  return (
    <div className="flex max-w-[75%] flex-col gap-2" data-testid="order-card">
      <div className="flex items-center gap-3">
        <span className="relative size-12 shrink-0 overflow-hidden rounded-card bg-border/40">
          <Image
            src={order.post.thumb_url}
            alt=""
            fill
            sizes="48px"
            className="object-cover"
          />
        </span>
        <div className="flex min-w-0 flex-col">
          <p className="truncate text-body font-semibold text-text">
            {order.post.caption}
          </p>
          <p className="text-micro text-text-2">
            {t("Order")} {order.order_number}
            {amount !== null ? ` · ${formatMoney(amount, order.currency)}` : ""}
          </p>
        </div>
      </div>
      <StatusPill status={order.status} className="self-start" />
      <ButtonLink
        kind="secondary"
        size="md"
        href={`/dashboard/orders/${order.id}`}
        className="focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent"
      >
        {t("View Order")}
      </ButtonLink>
    </div>
  );
}
