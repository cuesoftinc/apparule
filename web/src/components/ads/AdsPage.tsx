"use client";

// The centred column of the single-purpose console screens (review, payment,
// end, add budget, receipts).
import clsx from "clsx";
import Link from "next/link";
import type { ReactNode } from "react";

export function AdsPage({
  children,
  className,
  testId,
  state,
}: {
  children: ReactNode;
  className?: string;
  testId: string;
  state?: string;
}) {
  return (
    <div
      data-testid={testId}
      data-state={state}
      className={clsx(
        "mx-auto flex min-h-screen w-full max-w-[640px] flex-col px-6 pb-10",
        className,
      )}
    >
      {children}
    </div>
  );
}

/** A "What We Check" style list: an icon and a line per row. */
export function IconList({
  title,
  items,
}: {
  title: string;
  items: { icon: ReactNode; text: string }[];
}) {
  return (
    <section aria-label={title} className="mt-6">
      <h2 className="px-3 pb-2 text-body font-semibold text-text">{title}</h2>
      <ul className="flex flex-col">
        {items.map((item) => (
          <li
            key={item.text}
            className="flex items-center gap-3 border-b border-border px-3 py-4 text-body text-text last:border-b-0"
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
        "inline-flex h-12 w-full cursor-pointer items-center justify-center rounded-card text-[15px] font-bold transition-colors duration-120 ease-standard motion-reduce:transition-none",
        kind === "primary"
          ? "bg-accent text-on-accent hover:bg-accent-pressed active:bg-accent-pressed"
          : "bg-raised text-text hover:bg-hover active:bg-pressed",
      )}
    >
      {children}
    </Link>
  );
}
