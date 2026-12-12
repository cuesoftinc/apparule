// Order copy and rules the Orders panes share (Figma Web 06): filters, the
// status banner per state and role, the actions per state and role, and the
// timeline labels.
import { rateTotal, type CommissionRequest, type OrderStatus } from "@/models";
import { ORDER_STATUSES } from "@/models/entities/order";
import { formatDateUtc, formatMoney } from "@/lib/format";
import { pickLocale } from "@/i18n/active";
import { N_, translateMarked, tNow } from "@/i18n/marker";

export type OrdersRole = "customer" | "designer";
export type OrdersFilter = "all" | "in_progress" | "completed";

export const FILTERS: { key: OrdersFilter; label: string }[] = [
  { key: "all", label: N_("All") },
  { key: "in_progress", label: N_("In Progress") },
  { key: "completed", label: N_("Completed") },
];

const COMPLETED: readonly OrderStatus[] = [
  "delivered",
  "refunded",
  "declined",
  "cancelled",
];

export function matchesFilter(
  status: OrderStatus,
  filter: OrdersFilter,
): boolean {
  if (filter === "all") return true;
  const done = COMPLETED.includes(status);
  return filter === "completed" ? done : !done;
}

const statusWords = (status: string): string =>
  status
    .split("_")
    .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
    .join(" ");

// Every order status, so its label has catalog text.
ORDER_STATUSES.forEach((status) => N_(statusWords(status)));

/** Timeline rows the sweep records between statuses. */
const CLOCK_EVENTS: Record<string, string> = {
  due_reminder: N_("Due Date Reached"),
  due_reminder_7: N_("One Week Overdue"),
  refund_open: N_("Refund Opened"),
};

export function statusLabel(status: string): string {
  const clock = CLOCK_EVENTS[status];
  return translateMarked(clock ?? statusWords(status));
}

export const HAPPY_PATH: OrderStatus[] = [
  "requested",
  "quoted",
  "paid",
  "in_progress",
  "shipped",
  "delivered",
];

export type BannerIcon = "bell" | "check" | "alert";

export interface BannerCopy {
  icon: BannerIcon;
  title: string;
  line: string;
}

/** When a shipped order confirms itself: from the carrier's delivery when it reported one, else from shipping. */
function releaseWhen(order: CommissionRequest): string {
  if (order.shipping?.status === "delivered" && order.auto_release_at) {
    return tNow("on {date}, 14 days after the carrier delivered it", {
      date: new Intl.DateTimeFormat(pickLocale("en-US"), {
        month: "short",
        day: "numeric",
      }).format(new Date(order.auto_release_at)),
    });
  }
  return tNow("14 days after shipping");
}

/**
 * One line on what a settlement or a card dispute did to the payment, under the
 * banner; null when neither touched it.
 */
export function settlementNote(
  order: CommissionRequest,
  role: OrdersRole,
): string | null {
  const payment = order.payment;
  if (!payment) return null;
  const customer = order.customer.username;
  if (payment.chargeback === "open") {
    return role === "customer"
      ? tNow(
          "Your card issuer has an open dispute on this payment. The payout stays frozen until it is settled.",
        )
      : tNow(
          "The customer’s card issuer opened a dispute on this payment. The payout is frozen until it is settled.",
        );
  }
  if (payment.chargeback === "lost") {
    return role === "customer"
      ? tNow("The card dispute was settled and this payment went back to you.")
      : tNow(
          "The card dispute was settled in the customer’s favour, so this payment went back to them.",
        );
  }
  if (payment.chargeback === "won") {
    return tNow("The card dispute was settled and the payment stands.");
  }
  const refunded = payment.refunded_cents ?? order.refund_cents ?? 0;
  if (refunded > 0 && order.status !== "refunded") {
    const amount = formatMoney(refunded, order.currency);
    return role === "customer"
      ? tNow("{amount} of your payment was returned to you.", { amount })
      : tNow("{amount} of the payment was returned to {customer}.", {
          amount,
          customer,
        });
  }
  return null;
}

/** The customer's banner once the order is 14 days past its due date. */
function overdueBanner(designer: string): BannerCopy {
  return {
    icon: "alert",
    title: N_("Refund available"),
    line: tNow(
      "This order is more than 14 days past its due date. You can ask for your payment back, or keep waiting for {name}.",
      { name: designer },
    ),
  };
}

/** The designer's banner once the customer may ask for a refund. */
function refundOpenBanner(customer: string): BannerCopy {
  return {
    icon: "alert",
    title: N_("Refund open"),
    line: tNow(
      "This order is more than 14 days past its due date, so {customer} can ask for a refund. Ship it, or message them.",
      { customer: customer },
    ),
  };
}

export function bannerFor(
  order: CommissionRequest,
  role: OrdersRole,
): BannerCopy {
  const designer = order.designer.username;
  const customer = order.customer.username;
  if (role === "customer") {
    switch (order.status) {
      case "requested":
        return {
          icon: "bell",
          title: N_("Waiting for a quote"),
          line: tNow("{name} usually replies within a day.", {
            name: designer,
          }),
        };
      case "quoted":
        return {
          icon: "bell",
          title: N_("Quote received"),
          line: N_("Pay in Apparule so your money stays protected."),
        };
      case "paid":
        if (order.refund_open) return overdueBanner(designer);
        return {
          icon: "check",
          title: N_("Payment received"),
          line: tNow(
            "Your payment is held until you receive your order. {name} will start your outfit soon.",
            { name: designer },
          ),
        };
      case "in_progress":
        if (order.refund_open) return overdueBanner(designer);
        return {
          icon: "bell",
          title: N_("In progress"),
          line: tNow(
            "Your payment is held until you receive your order. {name} is making your outfit.",
            { name: designer },
          ),
        };
      case "shipped":
        return {
          icon: "bell",
          title: N_("On its way"),
          line: tNow(
            "Your payment is held until you receive your order. Confirm delivery once it arrives, or it confirms itself {releaseWhen}.",
            { releaseWhen: releaseWhen(order) },
          ),
        };
      case "delivered":
        return {
          icon: "check",
          title: N_("Delivered"),
          line: order.reviewed
            ? tNow("Thanks for your review.")
            : tNow("Your payment went to the designer. How was your order?"),
        };
      case "disputed":
        return {
          icon: "alert",
          title: N_("Dispute open"),
          line: N_(
            "Our team is reviewing it and will message you. Your payment stays held until they decide.",
          ),
        };
      case "refunded":
        return {
          icon: "check",
          title: N_("Refund issued"),
          line: N_("Your payment was returned to you."),
        };
      case "declined":
        return {
          icon: "alert",
          title: N_("Request declined"),
          line: tNow("{designer} can't take this one.", { designer: designer }),
        };
      case "cancelled":
        return {
          icon: "alert",
          title: N_("Request cancelled"),
          line: N_("This request was cancelled."),
        };
    }
  }
  switch (order.status) {
    case "requested":
      return {
        icon: "bell",
        title: N_("New request"),
        line: N_(
          "Send a quote with a price and a due date, or decline with a reason.",
        ),
      };
    case "quoted":
      return {
        icon: "bell",
        title: N_("Quote sent"),
        line: tNow("Waiting for {customer} to pay.", { customer: customer }),
      };
    case "paid":
      if (order.refund_open) return refundOpenBanner(customer);
      return {
        icon: "check",
        title: N_("Payment received"),
        line: N_(
          "The payment is held until delivery. Start the outfit when you are ready.",
        ),
      };
    case "in_progress":
      if (order.refund_open) return refundOpenBanner(customer);
      return {
        icon: "bell",
        title: N_("In progress"),
        line: N_("Mark it shipped once it leaves you."),
      };
    case "shipped":
      return {
        icon: "bell",
        title: N_("On its way"),
        line: tNow(
          "Waiting for {customer} to confirm delivery. The held payment releases when they do, or {releaseWhen}.",
          { customer: customer, releaseWhen: releaseWhen(order) },
        ),
      };
    case "delivered":
      return {
        icon: "check",
        title: N_("Delivered"),
        line: N_("The payout is on its way to you."),
      };
    case "disputed":
      return {
        icon: "alert",
        title: N_("Dispute open"),
        line: N_(
          "Our team is reviewing it and will message you. The payment is frozen until they decide.",
        ),
      };
    case "refunded":
      return {
        icon: "check",
        title: N_("Refund issued"),
        line: tNow("The payment was returned to {customer}.", {
          customer: customer,
        }),
      };
    case "declined":
      return {
        icon: "alert",
        title: N_("Request declined"),
        line: N_("You declined this request."),
      };
    case "cancelled":
      return {
        icon: "alert",
        title: N_("Request cancelled"),
        line: tNow("{customer} cancelled this request.", {
          customer: customer,
        }),
      };
  }
}

export type OrderActionKey =
  | "cancel"
  | "pay"
  | "reject"
  | "confirm"
  | "dispute"
  | "quote"
  | "decline"
  | "start"
  | "ship"
  | "message"
  | "support"
  | "review"
  | "refund";

export interface OrderAction {
  key: OrderActionKey;
  label: string;
  primary?: boolean;
}

/** The buttons under the timeline: the first of each state is the main one. */
export function actionsFor(
  order: CommissionRequest,
  role: OrdersRole,
): OrderAction[] {
  const other = role === "customer" ? tNow("Designer") : tNow("Customer");
  const message: OrderAction = {
    key: "message",
    label: tNow("Message {other}", { other: other }),
  };
  if (role === "customer") {
    switch (order.status) {
      case "requested":
        return [{ key: "cancel", label: N_("Cancel Request") }, message];
      case "quoted": {
        const price =
          order.quote_cents !== null
            ? ` ${formatMoney(order.quote_cents + (order.shipping?.selected ? rateTotal(order.shipping.selected) : 0), order.currency)}`
            : "";
        return [
          {
            key: "pay",
            label: tNow("Pay{price}", { price: price }),
            primary: true,
          },
          { key: "reject", label: N_("Decline Quote") },
          message,
        ];
      }
      case "paid":
      case "in_progress":
        return order.refund_open
          ? [
              { key: "refund", label: N_("Request Refund"), primary: true },
              message,
            ]
          : [message];
      case "shipped":
        return [
          { key: "confirm", label: N_("Confirm Delivery"), primary: true },
          message,
        ];
      case "delivered":
        return order.reviewed
          ? []
          : [{ key: "review", label: N_("Rate This Order"), primary: true }];
      case "disputed":
        return [{ key: "support", label: N_("Message Support") }];
      default:
        return [];
    }
  }
  switch (order.status) {
    case "requested":
      return [
        { key: "quote", label: N_("Send Quote"), primary: true },
        { key: "decline", label: N_("Decline") },
        message,
      ];
    case "quoted":
      return [{ key: "quote", label: N_("Edit Quote") }, message];
    case "paid":
      return [{ key: "start", label: N_("Mark In Progress") }, message];
    case "in_progress":
      return [{ key: "ship", label: N_("Mark Shipped") }, message];
    case "shipped":
      return [message];
    case "disputed":
      return [{ key: "support", label: N_("Message Support") }];
    default:
      return [];
  }
}

/** A dispute opens from the thread menu while the payout is still held. */
export function canOpenDispute(status: OrderStatus): boolean {
  return status === "paid" || status === "in_progress" || status === "shipped";
}

/** The statuses an order's due date still matters in. */
export const DUE_STATUSES: readonly OrderStatus[] = [
  "quoted",
  "paid",
  "in_progress",
  "shipped",
];

/** "Due 28 Dec" over "15 days left", counted in whole calendar days from the viewer's today. */
export function dueLine(
  dueAt: string,
  now: Date = new Date(),
): { title: string; line: string } {
  const due = new Date(dueAt);
  const days = Math.round(
    (Date.UTC(due.getUTCFullYear(), due.getUTCMonth(), due.getUTCDate()) -
      Date.UTC(now.getFullYear(), now.getMonth(), now.getDate())) /
      86_400_000,
  );
  return {
    title: tNow("Due {date}", { date: formatDateUtc(dueAt) }),
    line:
      days === 0
        ? tNow("Due today")
        : days > 0
          ? days === 1
            ? tNow("1 day left")
            : tNow("{count} days left", { count: days })
          : days === -1
            ? tNow("1 day overdue")
            : tNow("{count} days overdue", { count: -days }),
  };
}
