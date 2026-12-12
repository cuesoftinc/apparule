"use client";

// Web Page Header for the console: a back control, a centred title and one
// optional action on the right (Receipts, End).
import { Pressable } from "@/components/ui/Pressable";
import Link from "next/link";
import { ChevronLeft } from "@/components/icons";
import type { ReactNode } from "react";
import clsx from "clsx";
import { N_ } from "@/i18n/marker";

const ACTION =
  "cursor-pointer rounded-card px-2 py-1 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:-me-2";

export function AdsHeaderAction({
  href,
  onClick,
  children,
}: {
  href?: string;
  onClick?: () => void;
  children: ReactNode;
}) {
  if (href) {
    return (
      <Link href={href} className={ACTION}>
        {children}
      </Link>
    );
  }
  return (
    <Pressable type="button" onClick={onClick} className={ACTION}>
      {children}
    </Pressable>
  );
}

export function AdsHeader({
  title,
  backHref,
  backLabel = N_("Back"),
  action,
  bar = false,
  className,
}: {
  title: string;
  backHref: string;
  backLabel?: string;
  action?: ReactNode;
  /** The phone top bar's height, as the scaffold's header draws it. */
  bar?: boolean;
  className?: string;
}) {
  return (
    <header
      className={clsx(
        "grid grid-cols-[1fr_auto_1fr] items-center",
        bar ? "h-top-bar" : "h-[76px] pt-4",
        className,
      )}
    >
      <Link
        href={backHref}
        aria-label={backLabel}
        className="grid size-10 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
      >
        <ChevronLeft size={24} aria-hidden />
      </Link>
      <h1 className="text-body-lg font-bold text-text">{title}</h1>
      <div className="justify-self-end">{action}</div>
    </header>
  );
}
