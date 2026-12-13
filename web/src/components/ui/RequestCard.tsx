"use client";

// RequestCard — Figma Order Card: 64 px outfit thumb, title, "Designer ·
// name" (or "Customer ·" for the designer), price and the status badge. The
// whole card opens the order. A card whose content is 448 px or wider (a tablet list, a wide
// pane) lays its text out as one row, the price and the badge together at
// the right, so the badge never stands apart from the order it belongs to.
// `selected` marks the order open in the pane beside the list (from 880).
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import type { CommissionRequest } from "@/models";
import { formatMoney, type MoneyOptions } from "@/lib/format";
import { SELECTED_ROW } from "./selected-row";
import { StatusPill } from "./StatusPill";
import { useT } from "@/i18n/I18nProvider";

export type RequestCardRole = "customer" | "designer";

export interface RequestCardProps extends MoneyOptions {
  order: CommissionRequest;
  role: RequestCardRole;
  /** Link target; without it the card is plain content (the order summary). */
  href?: string;
  /** The order open beside the list (shown from 880, where they sit together). */
  selected?: boolean;
  className?: string;
}

export function RequestCard({
  order,
  role,
  href,
  selected = false,
  className,
  disambiguate,
}: RequestCardProps) {
  const t = useT();
  const counterparty =
    role === "customer" ? order.designer.username : order.customer.username;
  const amount = order.quote_cents ?? order.budget_cents;
  const price =
    amount !== null
      ? formatMoney(amount, order.currency, { disambiguate })
      : null;
  const classes = clsx(
    "@container flex w-full items-start gap-3 rounded-2xl bg-bg-elev p-4 text-start",
    "transition-colors duration-120 ease-standard motion-reduce:transition-none",
    href &&
      "cursor-pointer hover:bg-raised active:bg-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
    selected && SELECTED_ROW,
    className,
  );
  const body = (
    <>
      <span className="relative size-16 shrink-0 overflow-hidden rounded-card bg-border/40">
        <Image
          src={order.post.thumb_url}
          alt=""
          fill
          sizes="64px"
          className="object-cover"
        />
      </span>
      <span className="flex min-w-0 flex-1 flex-col gap-0.5 self-stretch @md:flex-row @md:items-center @md:gap-6">
        <span className="flex min-w-0 flex-col gap-0.5 @md:flex-1">
          <span className="truncate text-body font-semibold text-text">
            {order.post.caption}
          </span>
          <span className="truncate text-micro text-text-2">
            {role === "customer" ? t("Designer") : t("Customer")} ·{" "}
            {counterparty}
          </span>
        </span>
        <span className="flex items-center justify-between gap-2 @md:shrink-0 @md:justify-end @md:gap-4">
          {price !== null ? (
            <span className="tnum font-display text-body-lg font-bold text-text @md:min-w-28 @md:text-end">
              {price}
            </span>
          ) : (
            <span className="text-micro text-text-2">
              {t("Quote on request")}
            </span>
          )}
          {/* one badge column in a row layout, so the prices line up */}
          <span className="flex shrink-0 justify-end @md:w-28">
            <StatusPill status={order.status} />
          </span>
        </span>
      </span>
      <span className="sr-only">
        {t("Order {orderNumber}", { orderNumber: order.order_number })}
      </span>
    </>
  );
  return href ? (
    <Link
      href={href}
      data-role={role}
      data-status={order.status}
      data-selected={selected || undefined}
      aria-current={selected ? "true" : undefined}
      className={classes}
    >
      {body}
    </Link>
  ) : (
    <div data-role={role} data-status={order.status} className={classes}>
      {body}
    </div>
  );
}
