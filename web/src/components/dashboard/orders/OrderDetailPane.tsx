"use client";

// B3 order detail (Figma Web 06 · Order Detail): the outfit summary (opens
// the details), the status banner for this state and role, the progress
// timeline and the actions the lifecycle allows (order-lifecycle.md §2).
// Quote, decline, ship and confirm open centred dialogs; dispute and the
// thread are their own panes.
import { tNow } from "@/i18n/marker";
import { ApiError } from "@/lib/api";
import { OrderCurrencyNote } from "./OrderCurrencyNote";
import { useMemo, useState } from "react";
import { useRouter } from "next/navigation";
import { rateTotal, type CommissionRequest, type OrderStatus } from "@/models";
import { useOrder } from "@/controllers/use-orders";
import { Button } from "@/components/ui/Button";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { OrderTimelineRow } from "@/components/ui/OrderTimelineRow";
import { RequestCard } from "@/components/ui/RequestCard";
import { useToasts } from "../toast-context";
import { DeclineDialog, QuoteDialog, ShipDialog } from "./OrderDialogs";
import {
  OrderPane,
  OrderPaneError,
  OrderPaneLoading,
  OrderPaneNoAccess,
  OrderPaneNotFound,
  PaneSection,
} from "./OrderPane";
import { useViewerRole } from "./order-pane-data";
import {
  DUE_STATUSES,
  HAPPY_PATH,
  actionsFor,
  dueLine,
  bannerFor,
  settlementNote,
  statusLabel,
  type OrderActionKey,
} from "./orders-copy";
import { PaystackFeeNote } from "@/components/checkout/PaystackFeeNote";
import { PickupAddress } from "./PickupAddress";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { CalendarDays, FileText, Truck } from "@/components/icons";
import { ShippingSection } from "./ShippingSection";
import { ShippingDocuments } from "./ShippingDocuments";
import { TrackingTimeline } from "./TrackingTimeline";
import { uuid } from "@/lib/uuid";
import { ReviewCard } from "../reviews/ReviewCard";
import { ReviewFormDialog } from "../reviews/ReviewFormDialog";
import { ReplyDialog } from "../reviews/ReplyDialog";
import { reviewsRepo } from "@/models/repositories/reviews-repo";
import { WITHDRAW_NOTE } from "@/lib/account-deletion";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ConfirmDialog } from "@/components/ui/ConfirmDialog";

// Said when the carrier did not sell the label: the team is alerted and the order stays as it was.
const LABEL_UNAVAILABLE = N_(
  "We can't book delivery right now. We've been told and will sort it out; please try again later.",
);

const TERMINAL: OrderStatus[] = [
  "delivered",
  "refunded",
  "declined",
  "cancelled",
];

type Dialog =
  | null
  | "quote"
  | "decline"
  | "ship"
  | "cancel"
  | "confirm"
  | "refund"
  | "review"
  | "reply";

/** Done rows, the latest as current, then the steps still ahead as pending. */
export function buildTimeline(order: CommissionRequest) {
  const last = order.events.length - 1;
  const rows = order.events.map((event, i) => ({
    key: event.id,
    label: statusLabel(event.kind),
    timestamp: event.created_at,
    dot: i === last && !TERMINAL.includes(order.status) ? "current" : "done",
  }));
  // A delivered order ends green; refunded, declined and cancelled end on
  // the current dot.
  if (
    last >= 0 &&
    order.status !== "delivered" &&
    TERMINAL.includes(order.status)
  ) {
    rows[last]!.dot = "current";
  }
  const pathIndex = HAPPY_PATH.indexOf(order.status);
  const pending =
    pathIndex >= 0
      ? HAPPY_PATH.slice(pathIndex + 1).map((status) => ({
          key: `pending-${status}`,
          label: statusLabel(status),
          timestamp: undefined,
          dot: "pending",
        }))
      : [];
  return [...rows, ...pending] as {
    key: string;
    label: string;
    timestamp: string | undefined;
    dot: "done" | "current" | "pending";
  }[];
}

export function OrderDetailPane({ orderId }: { orderId: string }) {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const detail = useOrder(orderId);
  const order = detail.order;
  const { role } = useViewerRole(order);
  const [dialog, setDialog] = useState<Dialog>(null);
  const [paying, setPaying] = useState(false);
  const [shippingOff, setShippingOff] = useState(false);
  const timeline = useMemo(() => (order ? buildTimeline(order) : []), [order]);

  const toIndex = () => router.push("/dashboard/orders");
  if (detail.loading) return <OrderPaneLoading onBack={toIndex} />;
  if (detail.notFound) {
    return <OrderPaneNotFound title={t("Order")} onBack={toIndex} />;
  }
  if (detail.noAccess) {
    return <OrderPaneNoAccess title={t("Order")} onBack={toIndex} />;
  }
  if (detail.error || !order) {
    return (
      <OrderPaneError onBack={toIndex} onRetry={() => void detail.reload()} />
    );
  }

  const base = `/dashboard/orders/${order.id}`;
  const banner = bannerFor(order, role);
  const settlement = settlementNote(order, role);
  const actions = actionsFor(order, role);
  // A quoted order pays once its shipping is chosen, unless the deployment has no carrier.
  const needsShipping =
    role === "customer" && order.status === "quoted" && !shippingOff;
  const shippingChosen = Boolean(order.shipping?.selected);
  const due =
    order.due_at && DUE_STATUSES.includes(order.status)
      ? dueLine(order.due_at)
      : null;

  const run = (label: string, action: () => Promise<unknown>) =>
    action()
      .then(() => setDialog(null))
      .catch((e: unknown) =>
        showToast({
          kind: "error",
          message:
            e instanceof ApiError && e.code === "label_unavailable"
              ? tNow(LABEL_UNAVAILABLE)
              : tNow("Couldn't {label} — try again.", {
                  label: tNow(label),
                }),
        }),
      );

  const pay = async () => {
    setPaying(true);
    try {
      await detail.pay(uuid());
    } catch {
      showToast({ kind: "error", message: N_("Payment failed — try again.") });
    } finally {
      setPaying(false);
    }
  };

  const onAction = (key: OrderActionKey) => {
    switch (key) {
      case "message":
      case "support":
        return router.push(`${base}/thread`);
      case "dispute":
        return router.push(`${base}/dispute`);
      case "pay":
        return void pay();
      case "start":
        return void run(N_("start work"), () =>
          detail.setStatus("in_progress"),
        );
      case "quote":
        return setDialog("quote");
      case "decline":
        return setDialog("decline");
      case "ship":
        return setDialog("ship");
      case "cancel":
      case "reject":
        return setDialog("cancel");
      case "confirm":
        return setDialog("confirm");
      case "refund":
        return setDialog("refund");
      case "review":
        return setDialog("review");
    }
  };

  return (
    <OrderPane
      title={t("Order {orderNumber}", { orderNumber: order.order_number })}
      onBack={toIndex}
      testId="order-detail"
      footer={
        actions.length > 0 ? (
          <>
            {role === "customer" && order.status === "quoted" ? (
              <PaystackFeeNote
                currency={order.currency}
                feeRefunded={order.fee_refunded}
              />
            ) : null}
            {actions.map((action) => (
              <Button
                key={action.key}
                kind={action.primary ? "primary" : "secondary"}
                className="w-full"
                loading={action.key === "pay" && paying}
                disabled={
                  action.key === "pay" && needsShipping && !shippingChosen
                }
                onClick={() => onAction(action.key)}
                data-testid={`order-action-${action.key}`}
              >
                {action.label}
              </Button>
            ))}
          </>
        ) : undefined
      }
    >
      <div className="px-page py-2 md:-mx-4 md:px-0">
        <RequestCard
          order={order}
          role={role}
          href={`${base}/details`}
          className="max-w-[361px] md:max-w-none"
        />
      </div>
      <NoticeRow {...banner} testId="order-banner" flush />
      <div className="flex flex-col md:-mx-4">
        {due ? (
          <SettingsRow
            icon={CalendarDays}
            title={due.title}
            subtitle={due.line}
            testId="order-due"
          />
        ) : null}
        <SettingsRow
          icon={FileText}
          title={t("Order Details")}
          href={`${base}/details`}
          testId="order-details-link"
        />
      </div>
      {settlement ? (
        <NoticeRow
          icon={order.payment?.chargeback === "open" ? "alert" : "bell"}
          title={N_("Payment")}
          line={settlement}
          testId="order-settlement"
          flush
        />
      ) : null}
      {(order.quote_cents ?? order.budget_cents) !== null ? (
        <OrderCurrencyNote
          cents={
            (order.quote_cents ?? order.budget_cents)! +
            (role === "customer" && order.status === "quoted"
              ? order.shipping?.selected
                ? rateTotal(order.shipping.selected)
                : 0
              : 0)
          }
          currency={order.currency}
          showCharge={role === "customer" && order.status === "quoted"}
        />
      ) : null}
      {needsShipping ? (
        <ShippingSection
          order={order}
          detail={detail}
          onOff={() => setShippingOff(true)}
        />
      ) : null}
      {role === "designer" &&
      ["requested", "quoted", "paid", "in_progress"].includes(order.status) ? (
        <PickupAddress />
      ) : null}
      <PaneSection>{tNow("Progress")}</PaneSection>
      <ol
        className="px-page md:px-0"
        aria-label={t("Progress")}
        data-testid="order-timeline"
      >
        {timeline.map((row, i) => (
          <li key={row.key}>
            <OrderTimelineRow
              dot={row.dot}
              connector={i < timeline.length - 1 ? "drawn" : "none"}
              label={row.label}
              timestamp={row.timestamp}
            />
          </li>
        ))}
      </ol>

      {order.tracking || order.shipping?.tracking_number ? (
        <>
          <PaneSection>{tNow("Tracking")}</PaneSection>
          {order.tracking ? (
            <div className="md:-mx-4">
              <SettingsRow
                icon={Truck}
                title={t("Tracking number")}
                subtitle={order.tracking}
                wrapSubtitle
                testId="order-tracking"
              />
            </div>
          ) : null}
          {order.shipping?.tracking_number ? (
            <TrackingTimeline shipment={order.shipping} />
          ) : null}
        </>
      ) : null}

      {role === "designer" && order.shipping?.label_url ? (
        <ShippingDocuments shipment={order.shipping} />
      ) : null}

      {order.review ? (
        <>
          <PaneSection>{t("Your Review")}</PaneSection>
          <div className="px-page md:px-0" data-testid="order-review">
            <ReviewCard
              review={order.review}
              designerName={order.designer.username}
              onReply={() => setDialog("reply")}
            />
          </div>
        </>
      ) : null}

      <ReviewFormDialog
        orderId={order.id}
        designerName={order.designer.username}
        open={dialog === "review"}
        onOpenChange={(open) => setDialog(open ? "review" : null)}
        onSent={() => {
          setDialog(null);
          showToast({
            kind: "success",
            message: N_("Thanks for your review."),
          });
          void detail.reload();
        }}
      />
      <ReplyDialog
        review={dialog === "reply" ? (order.review ?? null) : null}
        onOpenChange={(open) => setDialog(open ? "reply" : null)}
        onSubmit={async (review, body) => {
          try {
            await reviewsRepo.reply(review.id, body);
            setDialog(null);
            void detail.reload();
          } catch {
            showToast({
              kind: "error",
              message: N_("Couldn't send the reply — try again."),
            });
          }
        }}
      />
      <QuoteDialog
        open={dialog === "quote"}
        onOpenChange={(open) => setDialog(open ? "quote" : null)}
        initialQuoteCents={order.quote_cents}
        currency={order.currency}
        onSubmit={({ quoteCents, dueAt }) =>
          run(N_("send the quote"), () => detail.quote(quoteCents, dueAt))
        }
      />
      <DeclineDialog
        open={dialog === "decline"}
        onOpenChange={(open) => setDialog(open ? "decline" : null)}
        onSubmit={({ reason, note }) =>
          run(N_("decline"), () => detail.decline(reason, note || undefined))
        }
      />
      <ShipDialog
        open={dialog === "ship"}
        onOpenChange={(open) => setDialog(open ? "ship" : null)}
        labelAuto={Boolean(order.shipping?.selected)}
        onSubmit={({ tracking }) =>
          run(N_("mark shipped"), () =>
            detail.setStatus("shipped", tracking || undefined),
          )
        }
      />
      <ConfirmDialog
        open={dialog === "cancel"}
        onOpenChange={(open) => setDialog(open ? "cancel" : null)}
        title={
          order.status === "quoted" ? t("Decline Quote?") : t("Cancel Request?")
        }
        body={
          order.status === "quoted"
            ? t("The order will be cancelled and the designer notified.")
            : WITHDRAW_NOTE
        }
        confirmLabel={
          order.status === "quoted" ? t("Decline Quote") : t("Cancel Request")
        }
        destructive
        onConfirm={() => run(N_("cancel"), () => detail.cancel())}
      />
      <ConfirmDialog
        open={dialog === "refund"}
        onOpenChange={(open) => setDialog(open ? "refund" : null)}
        title={t("Request Refund?")}
        body={t(
          "Support will review it and your payment stays held until they decide. {designer} is told.",
          { designer: order.designer.username },
        )}
        confirmLabel={t("Request Refund")}
        onConfirm={() =>
          run(N_("request the refund"), () => detail.dispute("overdue"))
        }
      />
      <ConfirmDialog
        open={dialog === "confirm"}
        onOpenChange={(open) => setDialog(open ? "confirm" : null)}
        title={t("Confirm Delivery?")}
        body={t(
          "This releases the payout to {designer}. Only confirm once you have the order in hand.",
          { designer: order.designer.username },
        )}
        confirmLabel={t("Confirm Delivery")}
        onConfirm={() =>
          run(N_("confirm delivery"), () => detail.confirmDelivery())
        }
      />
    </OrderPane>
  );
}
