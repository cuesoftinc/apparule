"use client";

// The open pane of the Orders frame (Figma Web 06): header with a back arrow
// and the title, the scrolling content, and the action buttons pinned to the
// foot of the pane from 880 px (inline under the content on a phone). From
// 744 the pane draws its content 16 px inside its box (the slot bleeds the
// box 16 px past the page edge, as the list's cards do), so the title, the
// card pictures, the notice and Progress sit on the page's content edges.
// The order's own pane drops its arrow from 880, where the list it came
// from sits beside it; a drill-in under the order (Details, Dispute, the
// thread) keeps its arrow back to the order at every width, its glyph on
// the content edge.
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import { Pressable } from "@/components/ui/Pressable";
import type { ReactNode } from "react";
import clsx from "clsx";
import { ChevronLeft, Lock } from "@/components/icons";
import { PaneError } from "@/components/dashboard/settings/PaneParts";
import { PageState } from "@/components/dashboard/page-scaffold";
import { EmptyState } from "@/components/ui/EmptyState";
import { OrderActionSkeleton, OrderDetailSkeleton } from "./OrdersSkeletons";
import { Bone } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

/** The arrow button of a pane header: from 744 its glyph on the edge. */
export const PANE_BACK =
  "absolute start-3 top-2 grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none md:static md:-ms-4";

/**
 * A heading inside a pane (Progress, Measurements, Delivery); `bled` when it
 * sits among rows that bleed their inset past the pane's content edge.
 */
export function PaneSection({
  children,
  bled = false,
}: {
  children: ReactNode;
  bled?: boolean;
}) {
  return (
    <h3
      className={clsx(
        "px-page pb-3 pt-4 text-body font-semibold text-text",
        !bled && "md:px-0",
      )}
    >
      {children}
    </h3>
  );
}

export function OrderPane({
  title,
  onBack,
  backLabel = N_("Back to orders"),
  drillIn = false,
  children,
  footer,
  testId,
}: {
  /** A string, or a placeholder while the order loads. */
  title: ReactNode;
  onBack: () => void;
  backLabel?: string;
  /** Opened from the order, not the list: the arrow shows at every width. */
  drillIn?: boolean;
  children: ReactNode;
  footer?: ReactNode;
  testId?: string;
}) {
  const t = useT();
  const { barProps } = useHideOnScroll({ below: 744 });
  return (
    <section
      aria-label={typeof title === "string" ? title : t("Order")}
      data-testid={testId}
      data-drill-in={drillIn || undefined}
      className="flex min-w-0 flex-1 flex-col pb-28 md:pb-6 min-[880px]:h-full min-[880px]:min-h-0 min-[880px]:pb-0"
    >
      <header
        {...barProps}
        data-pane-header=""
        className={clsx(
          PHONE_TOP_BAR,
          "flex h-top-bar shrink-0 items-center justify-center px-page md:h-auto md:min-h-10 md:justify-start md:gap-3",
        )}
      >
        <Pressable
          type="button"
          onClick={onBack}
          aria-label={backLabel}
          className={clsx(PANE_BACK, !drillIn && "min-[880px]:hidden")}
        >
          <ChevronLeft size={24} aria-hidden />
        </Pressable>
        <h2 className="truncate text-body-lg font-semibold text-text md:min-w-0 md:flex-1 md:font-display md:text-title-lg">
          {title}
        </h2>
      </header>
      <div className="flex min-h-0 flex-col pt-2 md:px-page min-[880px]:flex-1 min-[880px]:overflow-y-auto">
        {children}
      </div>
      {footer ? (
        <div className="flex shrink-0 flex-col gap-2 px-page py-2">
          {footer}
        </div>
      ) : null}
    </section>
  );
}

/** The pane title's place while the order loads. */
export function PaneTitleBone() {
  return (
    <span className="flex h-[26px] items-center md:h-[30px]" aria-hidden>
      <Bone className="h-4 w-40 rounded-pill" />
    </span>
  );
}

export function OrderPaneLoading({
  onBack,
  drillIn = false,
  backLabel,
}: {
  onBack: () => void;
  drillIn?: boolean;
  backLabel?: string;
}) {
  return (
    <OrderPane
      title={<PaneTitleBone />}
      onBack={onBack}
      drillIn={drillIn}
      backLabel={backLabel}
      testId="order-pane-loading"
      // the order's own pane draws its main action under Progress
      footer={drillIn ? undefined : <OrderActionSkeleton />}
    >
      <OrderDetailSkeleton />
    </OrderPane>
  );
}

export function OrderPaneError({
  onBack,
  onRetry,
  drillIn = false,
  backLabel,
}: {
  onBack: () => void;
  onRetry: () => void;
  drillIn?: boolean;
  backLabel?: string;
}) {
  const t = useT();
  return (
    <OrderPane
      title={t("Order")}
      onBack={onBack}
      drillIn={drillIn}
      backLabel={backLabel}
      testId="order-pane-error"
    >
      <PaneError title={t("Couldn't load this order")} onRetry={onRetry} />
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
  const t = useT();
  return (
    <OrderPane title={title} onBack={onBack} testId="order-pane-no-access">
      <PageState>
        <EmptyState
          context="profile"
          icon={Lock}
          title={t("You can’t view this order")}
          line={t("Only the buyer and the designer can see an order.")}
          ctaLabel={t("Back to Orders")}
          onCta={onBack}
        />
      </PageState>
    </OrderPane>
  );
}

/** The order the API cannot find (a 404): the same state the post and the profile draw. */
export function OrderPaneNotFound({
  title,
  onBack,
}: {
  title: string;
  onBack: () => void;
}) {
  const t = useT();
  return (
    <OrderPane title={title} onBack={onBack} testId="order-pane-not-found">
      <PageState>
        <EmptyState
          context="profile"
          icon={Lock}
          title={t("This order isn’t available")}
          line={t(
            "It may have been removed, or you may not have access to it.",
          )}
          ctaLabel={t("Back to Orders")}
          onCta={onBack}
        />
      </PageState>
    </OrderPane>
  );
}
