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
import {
  Fragment,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
  type FormEvent,
} from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { format, isToday } from "date-fns";
import {
  ArrowUp,
  ChevronLeft,
  MessageSquare,
  MoreHorizontal,
} from "lucide-react";
import type { CommissionRequest, OrderEvent } from "@/models";
import { formatMoney } from "@/lib/format";
import { useOrder } from "@/controllers/use-orders";
import { useThread, type OutgoingMessage } from "@/controllers/use-thread";
import { Avatar } from "@/components/ui/Avatar";
import { EmptyState } from "@/components/ui/EmptyState";
import { MenuItem, Popover } from "@/components/ui/Popover";
import { RequestCard } from "@/components/ui/RequestCard";
import { StatusPill } from "@/components/ui/StatusPill";
import { ThreadBubble } from "@/components/ui/ThreadBubble";
import { PaneError } from "@/components/dashboard/settings/PaneParts";
import { OrderPaneNoAccess } from "./OrderPane";
import { Bone } from "./OrdersSkeletons";
import { TrackingTimeline, TrackingTimelineSkeleton } from "./TrackingTimeline";
import { useViewerRole } from "./order-pane-data";
import { canOpenDispute } from "./orders-copy";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

const EVENT_NOTE: Record<string, string> = {
  quoted: "Quote sent",
  paid: "Payment received",
  in_progress: "Work started",
  shipped: "Order shipped",
  delivered: "Delivery confirmed",
  disputed: "Dispute opened",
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

function ThreadSkeleton() {
  const t = useT();
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label={t("Loading")}
      className="flex flex-col gap-4 px-4 pt-4"
    >
      <Bone className="h-3 w-16 self-center rounded-pill" />
      <Bone className="h-12 w-[55%] rounded-2xl" />
      <Bone className="h-10 w-[40%] self-end rounded-2xl" />
      <Bone className="h-12 w-[50%] rounded-2xl" />
    </div>
  );
}

export function OrderThreadPane({ orderId }: { orderId: string }) {
  const t = useT();
  const router = useRouter();
  const detail = useOrder(orderId);
  const order = detail.order;
  const { role, viewerPartyId, counterparty } = useViewerRole(order);
  const thread = useThread(orderId, viewerPartyId);
  const [draft, setDraft] = useState("");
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
  if (detail.noAccess) {
    return (
      <OrderPaneNoAccess
        title={t("Order")}
        onBack={() => router.push("/dashboard/orders")}
      />
    );
  }

  const send = (e: FormEvent) => {
    e.preventDefault();
    const body = draft.trim();
    if (!body) return;
    setDraft("");
    void thread.send(body);
  };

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
      className="flex min-w-0 flex-1 flex-col pb-28 md:h-[calc(100dvh-72px)] md:min-h-0 md:pb-0 min-[880px]:h-full"
    >
      <header
        data-pane-header=""
        className="flex h-[67px] shrink-0 items-end gap-2 border-b border-border px-3 pb-2 md:h-auto md:min-h-10 md:items-center md:gap-3 md:border-b-0 md:px-4 md:pb-0"
      >
        <button
          type="button"
          onClick={toOrder}
          aria-label={t("Back to order")}
          className="grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none md:-ms-4 md:-me-1"
        >
          <ChevronLeft size={24} aria-hidden />
        </button>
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
        ) : null}
        <div className="flex min-w-0 flex-1 flex-col pb-0.5 md:flex-row md:items-baseline md:gap-2 md:pb-0">
          <h2 className="truncate text-body font-semibold leading-5 text-text md:shrink-0 md:font-display md:text-title md:leading-[26px]">
            {counterparty || t("Order thread")}
          </h2>
          {order ? (
            <p className="truncate text-micro text-text-2 md:text-body">
              {t("Order")} {order.order_number}
            </p>
          ) : null}
        </div>
        <Popover
          trigger={
            <button
              type="button"
              aria-label={t("Order options")}
              className="grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none md:-me-2"
            >
              <MoreHorizontal size={24} aria-hidden />
            </button>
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
        className="flex min-h-0 flex-1 flex-col gap-3 overflow-y-auto px-4 py-4"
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
        ) : null}
        {thread.loading || (detail.loading && !order) ? (
          <>
            <ThreadSkeleton />
            {order?.shipping?.tracking_number ? (
              <div className="rounded-2xl bg-raised py-4 md:px-4">
                <TrackingTimelineSkeleton />
              </div>
            ) : null}
          </>
        ) : failed ? (
          <PaneError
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
                    <div className="flex items-end gap-2">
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
            {order?.shipping?.tracking_number ? (
              <div className="flex flex-col gap-3 rounded-2xl bg-raised py-4 md:px-4">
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

      <form
        onSubmit={send}
        className="sticky bottom-[76px] z-10 flex shrink-0 items-center gap-2 bg-bg px-4 pb-2 pt-2 md:static md:pb-0"
      >
        <label htmlFor="thread-draft" className="sr-only">
          {t("Message")} {counterparty}
        </label>
        <div className="flex h-12 flex-1 items-center rounded-pill border border-border ps-5 pe-1.5 transition-colors duration-120 ease-standard focus-within:border-accent motion-reduce:transition-none">
          <input
            id="thread-draft"
            placeholder={t("Message")}
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            maxLength={1000}
            autoComplete="off"
            className="min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
          />
          <button
            type="submit"
            aria-label={t("Send")}
            disabled={draft.trim().length === 0}
            className="grid size-9 shrink-0 cursor-pointer place-items-center rounded-pill bg-accent text-on-accent transition-[color,background-color,border-color,transform] duration-120 ease-standard enabled:hover:bg-accent-pressed enabled:active:bg-accent-pressed enabled:active:scale-90 motion-reduce:active:scale-100 disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
          >
            <ArrowUp size={20} aria-hidden />
          </button>
        </div>
      </form>
    </section>
  );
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
      <Link
        href={`/dashboard/orders/${order.id}`}
        className="inline-flex h-11 cursor-pointer items-center justify-center rounded-card bg-raised px-5 text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
      >
        {t("View Order")}
      </Link>
    </div>
  );
}
