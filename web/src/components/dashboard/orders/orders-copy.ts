// Order copy and rules the Orders panes share (Figma Web 06): filters, the
// status banner per state and role, the actions per state and role, and the
// timeline labels.
import { rateTotal, type CommissionRequest, type OrderStatus } from "@/models";
import { format } from "date-fns";
import { formatMoney } from "@/lib/format";

export type OrdersRole = "customer" | "designer";
export type OrdersFilter = "all" | "in_progress" | "completed";

export const FILTERS: { key: OrdersFilter; label: string }[] = [
  { key: "all", label: "All" },
  { key: "in_progress", label: "In Progress" },
  { key: "completed", label: "Completed" },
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

export function statusLabel(status: string): string {
  return status
    .split("_")
    .map((w) => w.charAt(0).toUpperCase() + w.slice(1))
    .join(" ");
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
    return `on ${format(new Date(order.auto_release_at), "MMM d")}, 14 days after the carrier delivered it`;
  }
  return "14 days after shipping";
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
          title: "Waiting for a quote",
          line: `${designer} usually replies within a day.`,
        };
      case "quoted":
        return {
          icon: "bell",
          title: "Quote received",
          line: "Pay in Apparule so your money stays protected.",
        };
      case "paid":
        return {
          icon: "check",
          title: "Payment received",
          line: `Your payment is held until you receive your order. ${designer} will start your outfit soon.`,
        };
      case "in_progress":
        return {
          icon: "bell",
          title: "In progress",
          line: `Your payment is held until you receive your order. ${designer} is making your outfit.`,
        };
      case "shipped":
        return {
          icon: "bell",
          title: "On its way",
          line: `Your payment is held until you receive your order. Confirm delivery once it arrives, or it confirms itself ${releaseWhen(order)}.`,
        };
      case "delivered":
        return {
          icon: "check",
          title: "Delivered",
          line: order.reviewed
            ? "Thanks for your review."
            : "Your payment went to the designer. How was your order?",
        };
      case "disputed":
        return {
          icon: "alert",
          title: "Dispute open",
          line: "Our team is reviewing it and will message you. Your payment stays held until they decide.",
        };
      case "refunded":
        return {
          icon: "check",
          title: "Refund issued",
          line: "Your payment was returned to you.",
        };
      case "declined":
        return {
          icon: "alert",
          title: "Request declined",
          line: `${designer} can't take this one.`,
        };
      case "cancelled":
        return {
          icon: "alert",
          title: "Request cancelled",
          line: "This request was cancelled.",
        };
    }
  }
  switch (order.status) {
    case "requested":
      return {
        icon: "bell",
        title: "New request",
        line: "Send a quote with a price and a due date, or decline with a reason.",
      };
    case "quoted":
      return {
        icon: "bell",
        title: "Quote sent",
        line: `Waiting for ${customer} to pay.`,
      };
    case "paid":
      return {
        icon: "check",
        title: "Payment received",
        line: "The payment is held until delivery. Start the outfit when you are ready.",
      };
    case "in_progress":
      return {
        icon: "bell",
        title: "In progress",
        line: "Mark it shipped once it leaves you.",
      };
    case "shipped":
      return {
        icon: "bell",
        title: "On its way",
        line: `Waiting for ${customer} to confirm delivery. The held payment releases when they do, or ${releaseWhen(order)}.`,
      };
    case "delivered":
      return {
        icon: "check",
        title: "Delivered",
        line: "The payout is on its way to you.",
      };
    case "disputed":
      return {
        icon: "alert",
        title: "Dispute open",
        line: "Our team is reviewing it and will message you. The payment is frozen until they decide.",
      };
    case "refunded":
      return {
        icon: "check",
        title: "Refund issued",
        line: `The payment was returned to ${customer}.`,
      };
    case "declined":
      return {
        icon: "alert",
        title: "Request declined",
        line: "You declined this request.",
      };
    case "cancelled":
      return {
        icon: "alert",
        title: "Request cancelled",
        line: `${customer} cancelled this request.`,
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
  | "review";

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
  const other = role === "customer" ? "Designer" : "Customer";
  const message: OrderAction = { key: "message", label: `Message ${other}` };
  if (role === "customer") {
    switch (order.status) {
      case "requested":
        return [{ key: "cancel", label: "Cancel Request" }];
      case "quoted": {
        const price =
          order.quote_cents !== null
            ? ` ${formatMoney(order.quote_cents + (order.shipping?.selected ? rateTotal(order.shipping.selected) : 0), order.currency)}`
            : "";
        return [
          { key: "pay", label: `Pay${price}`, primary: true },
          { key: "reject", label: "Decline Quote" },
        ];
      }
      case "paid":
      case "in_progress":
        return [message];
      case "shipped":
        return [
          { key: "confirm", label: "Confirm Delivery", primary: true },
          message,
        ];
      case "delivered":
        return order.reviewed
          ? []
          : [{ key: "review", label: "Rate This Order", primary: true }];
      case "disputed":
        return [{ key: "support", label: "Message Support" }];
      default:
        return [];
    }
  }
  switch (order.status) {
    case "requested":
      return [
        { key: "quote", label: "Send Quote", primary: true },
        { key: "decline", label: "Decline" },
      ];
    case "quoted":
      return [{ key: "quote", label: "Edit Quote" }, message];
    case "paid":
      return [{ key: "start", label: "Mark In Progress" }, message];
    case "in_progress":
      return [{ key: "ship", label: "Mark Shipped" }, message];
    case "shipped":
      return [message];
    case "disputed":
      return [{ key: "support", label: "Message Support" }];
    default:
      return [];
  }
}

/** A dispute opens from the thread menu while the payout is still held. */
export function canOpenDispute(status: OrderStatus): boolean {
  return status === "paid" || status === "in_progress" || status === "shipped";
}
