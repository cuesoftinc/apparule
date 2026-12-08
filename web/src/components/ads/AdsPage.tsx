"use client";

// The single-purpose console screens (review, payment, end, add budget,
// receipts) on the desktop page scaffold. Under 744 the phone column stands
// (24 px sides, the centred Web Page Header); from 744 the page takes the
// scaffold's content column with the title left at its edge, the content in
// a readable main column and, from 1024, an aside column beside it. Empty,
// error and no-access messages sit in <AdsState>, centred in the space left.
import clsx from "clsx";
import Link from "next/link";
import type { ReactNode } from "react";
import {
  AppPage,
  PageBody,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { AdsPageHeader } from "./AdsPageHeader";

export function AdsPage({
  children,
  className,
  testId,
  state,
  title,
  backHref,
  backLabel,
  action,
}: {
  children: ReactNode;
  className?: string;
  testId: string;
  state?: string;
  title: string;
  backHref: string;
  backLabel: string;
  /** One control on the title row (End, Receipts). */
  action?: ReactNode;
}) {
  return (
    <AppPage className={clsx("max-md:px-6 max-md:pb-10", className)}>
      <div data-testid={testId} data-state={state} className="contents">
        <AdsPageHeader
          title={title}
          backHref={backHref}
          backLabel={backLabel}
          action={action}
        />
        {children}
      </div>
    </AppPage>
  );
}

/**
 * The body of a console screen: one main column at reading width; with an
 * aside, the aside sits beside it from 1024 (summary, payment) and under it
 * below that.
 */
export function AdsBody({
  children,
  aside,
  actions,
  wide = false,
  className,
}: {
  children: ReactNode;
  aside?: ReactNode;
  /** A list or table: the whole content column, not the reading width. */
  wide?: boolean;
  /** Under the aside on a phone, under the main column from 1024. */
  actions?: ReactNode;
  className?: string;
}) {
  return (
    <PageBody
      className={clsx(
        wide
          ? "lg:grid lg:grid-cols-1"
          : "lg:grid lg:content-start lg:items-start lg:gap-x-12",
        !wide &&
          (aside
            ? "lg:grid-cols-[minmax(0,1fr)_360px] xl:grid-cols-[minmax(0,1fr)_400px]"
            : "lg:grid-cols-[minmax(0,640px)]"),
        className,
      )}
    >
      <div
        data-ads-main=""
        className="flex min-w-0 flex-col lg:col-start-1 lg:row-start-1"
      >
        {children}
      </div>
      {aside ? (
        <aside
          data-ads-aside=""
          className="flex min-w-0 flex-col lg:col-start-2 lg:row-span-2 lg:row-start-1"
        >
          {aside}
        </aside>
      ) : null}
      {actions ? (
        <div
          data-ads-actions=""
          className="flex min-w-0 flex-col lg:col-start-1 lg:row-start-2"
        >
          {actions}
        </div>
      ) : null}
    </PageBody>
  );
}

/** An empty, error or no-access message, centred in the space left. */
export function AdsState({ children }: { children: ReactNode }) {
  return <PageState>{children}</PageState>;
}

/** A "What We Check" style list: an icon and a line per row. */
export function IconList({
  title,
  items,
  className = "mt-6",
}: {
  title: string;
  items: { icon: ReactNode; text: string }[];
  className?: string;
}) {
  return (
    <section aria-label={title} className={className}>
      <h2 className="px-3 pb-2 text-body font-semibold text-text md:px-0">
        {title}
      </h2>
      <ul className="flex flex-col">
        {items.map((item) => (
          <li
            key={item.text}
            className="flex items-center gap-3 border-b border-border px-3 py-4 text-body text-text last:border-b-0 md:px-0"
          >
            <span className="shrink-0 text-text">{item.icon}</span>
            {item.text}
          </li>
        ))}
      </ul>
    </section>
  );
}

/** The 60 px circle with a glyph over a title and a line (review results). */
export function ResultHeader({
  icon,
  tone,
  title,
  body,
  children,
}: {
  icon: ReactNode;
  tone: "success" | "accent" | "error";
  title: string;
  body: string;
  children?: ReactNode;
}) {
  return (
    <div className="mt-6 flex flex-col items-center gap-2 text-center">
      <span
        className={clsx(
          "mb-1 grid size-[46px] place-items-center rounded-pill",
          tone === "success" && "bg-fits-tint text-success",
          tone === "accent" && "bg-accent-tint text-accent",
          tone === "error" && "bg-raised text-error",
        )}
      >
        {icon}
      </span>
      <h2 className="text-title font-bold text-text">{title}</h2>
      <p className="max-w-[300px] text-body text-text-2">{body}</p>
      {children}
    </div>
  );
}

/** A button-shaped link (a route change that looks like a button). */
export function ButtonLink({
  href,
  kind = "primary",
  children,
}: {
  href: string;
  kind?: "primary" | "tonal";
  children: ReactNode;
}) {
  return (
    <Link
      href={href}
      className={clsx(
        "inline-flex h-12 w-full cursor-pointer items-center justify-center rounded-card text-[15px] font-bold transition-[color,background-color,border-color,transform] duration-120 ease-standard motion-reduce:transition-none",
        kind === "primary"
          ? "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed active:scale-[0.98] motion-reduce:active:scale-100"
          : "bg-raised text-text hover:bg-hover active:bg-pressed",
      )}
    >
      {children}
    </Link>
  );
}
