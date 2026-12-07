"use client";

// The open pane of the Orders frame (Figma Web 06): header with a back arrow
// and the title (left-aligned from 744, the arrow gone from 880 where the
// list sits beside it), the scrolling content, and the action buttons pinned
// to the foot of the pane from 880 px (inline under the content on a phone).
import type { ReactNode } from "react";
import { ChevronLeft, Lock } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { PaneError } from "@/components/dashboard/settings/PaneParts";
import { OrderDetailSkeleton } from "./OrdersSkeletons";

export function OrderPane({
  title,
  onBack,
  backLabel = "Back to orders",
  children,
  footer,
  testId,
}: {
  title: string;
  onBack: () => void;
  backLabel?: string;
  children: ReactNode;
  footer?: ReactNode;
  testId?: string;
}) {
  return (
    <section
      aria-label={title}
      data-testid={testId}
      className="flex min-w-0 flex-1 flex-col pb-28 md:pb-6 min-[880px]:h-full min-[880px]:min-h-0 min-[880px]:pb-0"
    >
      {/* The phone's centred title under 744; from 744 the title sits left
          like the page's, the arrow back to the list only while the list
          is not beside it (under 880). */}
      <header className="relative flex h-[67px] shrink-0 items-end justify-center px-4 pb-2.5 md:h-auto md:min-h-10 md:items-center md:justify-start md:gap-3 md:pb-0">
        <button
          type="button"
          onClick={onBack}
          aria-label={backLabel}
          className="absolute left-3 top-[26px] grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:static md:-ml-2 min-[880px]:hidden"
        >
          <ChevronLeft size={24} aria-hidden />
        </button>
        <h2 className="truncate text-body-lg font-semibold text-text md:min-w-0 md:flex-1 md:font-display md:text-title">
          {title}
        </h2>
      </header>
      <div className="flex min-h-0 flex-col pt-2 min-[880px]:flex-1 min-[880px]:overflow-y-auto">
        {children}
      </div>
      {footer ? (
        <div className="flex shrink-0 flex-col gap-2 px-4 py-2">{footer}</div>
      ) : null}
    </section>
  );
}

export function OrderPaneLoading({ onBack }: { onBack: () => void }) {
  return (
    <OrderPane title="Order" onBack={onBack} testId="order-pane-loading">
      <OrderDetailSkeleton />
    </OrderPane>
  );
}

export function OrderPaneError({
  onBack,
  onRetry,
}: {
  onBack: () => void;
  onRetry: () => void;
}) {
  return (
    <OrderPane title="Order" onBack={onBack} testId="order-pane-error">
      <PaneError title="Couldn't load this order" onRetry={onRetry} />
    </OrderPane>
  );
}

export function OrderPaneNoAccess({
  title,
  onBack,
}: {
  title: string;
  onBack: () => void;
}) {
  return (
    <OrderPane title={title} onBack={onBack} testId="order-pane-no-access">
      <div
        role="alert"
        className="flex flex-1 flex-col items-center justify-center gap-2 px-6 py-16 text-center"
      >
        <span className="mb-1 grid size-[60px] place-items-center rounded-pill bg-accent-tint text-accent">
          <Lock size={24} aria-hidden />
        </span>
        <h3 className="font-display text-body-lg font-bold text-text">
          You can&apos;t view this order
        </h3>
        <p className="max-w-80 text-body text-text-2">
          Only the buyer and the designer can see an order.
        </p>
        <Button kind="tonal" size="sm" className="mt-2" onClick={onBack}>
          Back to Orders
        </Button>
      </div>
    </OrderPane>
  );
}
