"use client";

// The You shortcuts (R15): one row of pills under your own profile header:
// Orders, Saved (a shopper's Looks tab is their saved looks), the Try-On
// Vault and, for a designer, the Designer Studio.
import Link from "next/link";
import clsx from "clsx";
import { SkeletonBlock } from "@/components/ui/Skeleton";

const PILL =
  "inline-flex h-8 shrink-0 cursor-pointer items-center whitespace-nowrap rounded-pill border border-border bg-bg-elev px-3 text-micro font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none";

export function YouShortcuts({
  designer,
  onSaved,
  className,
}: {
  designer: boolean;
  /** Shows the saved looks (the Looks tab of a shopper's own profile). */
  onSaved: () => void;
  className?: string;
}) {
  return (
    <nav
      aria-label="Your shortcuts"
      className={clsx(
        "flex gap-2 overflow-x-auto px-4 pb-3 md:px-0",
        className,
      )}
    >
      <Link href="/dashboard/orders" prefetch={false} className={PILL}>
        Orders
      </Link>
      {designer ? null : (
        <button type="button" onClick={onSaved} className={PILL}>
          Saved
        </button>
      )}
      <Link href="/dashboard/vault" prefetch={false} className={PILL}>
        Try-On Vault
      </Link>
      {designer ? (
        <Link href="/dashboard/studio" prefetch={false} className={PILL}>
          Studio
        </Link>
      ) : null}
    </nav>
  );
}

/** The loading drawing: the row's pill height and spacing. */
export function YouShortcutsSkeleton({ className }: { className?: string }) {
  return (
    <div
      aria-hidden
      data-testid="you-shortcuts-skeleton"
      className={clsx("flex gap-2 px-4 pb-3 md:px-0", className)}
    >
      <SkeletonBlock className="h-8 w-[76px] rounded-pill" />
      <SkeletonBlock className="h-8 w-[76px] rounded-pill" />
      <SkeletonBlock className="h-8 w-[104px] rounded-pill" />
    </div>
  );
}
