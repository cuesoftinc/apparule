"use client";

// Order thread (Figma Web 06 · Order Thread): the conversation about one
// order, in the open pane. Header with the counterparty and the order number
// plus a menu; the outfit summary, day separators, bubbles, the order card
// and the status notes between them; the composer at the foot.
import { Fragment, useMemo, useRef, useState, type FormEvent } from "react";
import Image from "next/image";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { format, isToday } from "date-fns";
import { ArrowUp, ChevronLeft, MoreHorizontal } from "lucide-react";
import type { CommissionRequest, OrderEvent } from "@/models";
import { formatMoney } from "@/lib/format";
import { useOrder } from "@/controllers/use-orders";
import { useThread, type OutgoingMessage } from "@/controllers/use-thread";
import { Avatar } from "@/components/ui/Avatar";
import { MenuItem, Popover } from "@/components/ui/Popover";
import { RequestCard } from "@/components/ui/RequestCard";
import { StatusPill } from "@/components/ui/StatusPill";
import { ThreadBubble } from "@/components/ui/ThreadBubble";
import { PaneError } from "@/components/dashboard/settings/PaneParts";
import { OrderPaneNoAccess } from "./OrderPane";
import { Bone } from "./OrdersSkeletons";
import { useViewerRole } from "./order-pane-data";
import { canOpenDispute } from "./orders-copy";

const EVENT_NOTE: Record<string, string> = {
  quoted: "Quote sent",
  paid: "Payment received",
  in_progress: "Work started",
  shipped: "Order shipped",
  delivered: "Delivery confirmed",
  disputed: "Dispute opened",
  refunded: "Refund issued",
  declined: "Request declined",
  cancelled: "Request cancelled",
};

type Item =
  | { type: "message"; at: string; message: OutgoingMessage }
  | { type: "note"; at: string; event: OrderEvent };

function dayLabel(iso: string): string {
  const date = new Date(iso);
  return isToday(date) ? "Today" : format(date, "EEE, MMM d");
}

function Pill({ children }: { children: string }) {
  return (
    <p className="mx-auto w-fit rounded-pill bg-raised px-3 py-1 text-micro text-text-2">
      {children}
    </p>
  );
}

function ThreadSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Loading"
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

  const toOrder = () => router.push(`/dashboard/orders/${orderId}`);
  if (detail.noAccess) {
    return (
      <OrderPaneNoAccess
        title="Order"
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
      aria-label={`Order thread with ${counterparty || "the designer"}`}
      data-testid="order-thread-pane"
      className="flex min-w-0 flex-1 flex-col pb-28 min-[880px]:sticky min-[880px]:top-0 min-[880px]:h-screen min-[880px]:pb-6"
    >
      <header className="flex h-[67px] shrink-0 items-end gap-2 border-b border-border px-3 pb-2">
        <button
          type="button"
          onClick={toOrder}
          aria-label="Back to order"
          className="grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none"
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
        <div className="flex min-w-0 flex-1 flex-col pb-0.5">
          <h2 className="truncate text-body font-semibold leading-5 text-text">
            {counterparty || "Order thread"}
          </h2>
          {order ? (
            <p className="truncate text-micro text-text-2">
              Order {order.order_number}
            </p>
          ) : null}
        </div>
        <Popover
          trigger={
            <button
              type="button"
              aria-label="Order options"
              className="grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none"
            >
              <MoreHorizontal size={24} aria-hidden />
            </button>
          }
        >
          <MenuItem label="View Order" onSelect={toOrder} />
          {order && canOpenDispute(order.status) ? (
            <MenuItem
              label="Open a Dispute"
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
          <RequestCard
            order={order}
            role={role}
            href={`/dashboard/orders/${orderId}/details`}
            className="max-w-[361px]"
          />
        ) : null}
        {thread.loading || (detail.loading && !order) ? (
          <ThreadSkeleton />
        ) : failed ? (
          <PaneError
            title="Couldn't load messages"
            onRetry={() => {
              thread.reload();
              void detail.reload();
            }}
          />
        ) : empty && items.length === 0 ? (
          <div className="flex flex-1 flex-col items-center justify-center gap-1 py-16 text-center">
            <h3 className="font-display text-body-lg font-bold text-text">
              No messages yet
            </h3>
            <p className="max-w-80 text-body text-text-2">
              Say hello to {counterparty}. Messages about this order stay here.
            </p>
          </div>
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
        className="sticky bottom-[76px] z-10 flex shrink-0 items-center gap-2 bg-bg px-4 pb-2 pt-2 min-[880px]:static min-[880px]:pb-0"
      >
        <label htmlFor="thread-draft" className="sr-only">
          Message {counterparty}
        </label>
        <div className="flex h-12 flex-1 items-center rounded-pill border border-border pl-5 pr-1.5 transition-colors duration-120 ease-standard focus-within:border-accent motion-reduce:transition-none">
          <input
            id="thread-draft"
            placeholder="Message"
            value={draft}
            onChange={(e) => setDraft(e.target.value)}
            maxLength={1000}
            autoComplete="off"
            className="min-w-0 flex-1 bg-transparent text-body text-text outline-none placeholder:text-text-2"
          />
          <button
            type="submit"
            aria-label="Send"
            disabled={draft.trim().length === 0}
            className="grid size-9 shrink-0 cursor-pointer place-items-center rounded-pill bg-accent text-on-accent transition-colors duration-120 ease-standard enabled:hover:bg-accent-pressed enabled:active:bg-accent-pressed disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none"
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
            Order {order.order_number}
            {amount !== null ? ` · ${formatMoney(amount, order.currency)}` : ""}
          </p>
        </div>
      </div>
      <StatusPill status={order.status} className="self-start" />
      <Link
        href={`/dashboard/orders/${order.id}`}
        className="inline-flex h-11 cursor-pointer items-center justify-center rounded-card bg-raised px-5 text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none"
      >
        View Order
      </Link>
    </div>
  );
}
