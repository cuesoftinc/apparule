"use client";

// The open pane of the Orders frame (Figma Web 06): header with a back arrow
// and the title, the scrolling content, and the action buttons pinned to the
// foot of the pane from 880 px (inline under the content on a phone).
import type { ReactNode } from "react";
import { Lock } from "lucide-react";
import { Button } from "@/components/ui/Button";
import {
  PaneError,
  PaneHeader,
} from "@/components/dashboard/settings/PaneParts";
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
      className="flex min-w-0 flex-1 flex-col pb-28 min-[880px]:sticky min-[880px]:top-0 min-[880px]:h-screen min-[880px]:pb-6"
    >
      <PaneHeader
        title={title}
        headingLevel={2}
        onBack={onBack}
        backLabel={backLabel}
      />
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
