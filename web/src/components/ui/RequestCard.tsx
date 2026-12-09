"use client";

// RequestCard — Figma Order Card: 64 px outfit thumb, title, "Designer ·
// name" (or "Customer ·" for the designer), price and the status badge. The
// whole card opens the order.
import clsx from "clsx";
import Image from "next/image";
import Link from "next/link";
import type { CommissionRequest } from "@/models";
import { formatMoney, type MoneyOptions } from "@/lib/format";
import { StatusPill } from "./StatusPill";

export type RequestCardRole = "customer" | "designer";

export interface RequestCardProps extends MoneyOptions {
  order: CommissionRequest;
  role: RequestCardRole;
  /** Link target; without it the card is plain content (the order summary). */
  href?: string;
  className?: string;
}

export function RequestCard({
  order,
  role,
  href,
  className,
  disambiguate,
}: RequestCardProps) {
  const counterparty =
    role === "customer" ? order.designer.username : order.customer.username;
  const amount = order.quote_cents ?? order.budget_cents;
  const price =
    amount !== null
      ? formatMoney(amount, order.currency, { disambiguate })
      : null;
  const classes = clsx(
    "flex w-full items-start gap-3 rounded-2xl bg-bg-elev p-4 text-left",
    "transition-colors duration-120 ease-standard motion-reduce:transition-none",
    href &&
      "cursor-pointer hover:bg-raised active:bg-hover focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent",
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
      <span className="flex min-w-0 flex-1 flex-col gap-0.5 self-stretch">
        <span className="truncate text-body font-semibold text-text">
          {order.post.caption}
        </span>
        <span className="truncate text-micro text-text-2">
          {role === "customer" ? "Designer" : "Customer"} · {counterparty}
        </span>
        <span className="flex items-center justify-between gap-2">
          {price !== null ? (
            <span className="tnum font-display text-body-lg font-bold text-text">
              {price}
            </span>
          ) : (
            <span className="text-micro text-text-2">Quote on request</span>
          )}
          <StatusPill status={order.status} />
        </span>
      </span>
    </>
  );
  return href ? (
    <Link
      href={href}
      data-role={role}
      data-status={order.status}
      aria-label={`Order ${order.order_number}, ${order.post.caption}`}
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
