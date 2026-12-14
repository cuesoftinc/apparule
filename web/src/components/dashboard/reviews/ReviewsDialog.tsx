"use client";

// ReviewsDialog — the reviews of one designer or one look: the average and
// count, then each review with the designer's reply, Report on the ones the
// viewer did not write and Reply for the designer. The skeleton has the shape
// of the loaded list.
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import { Star } from "@/components/icons";
import type { Review } from "@/models";
import { useReviews, type ReviewScope } from "@/controllers/use-reviews";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Sheet } from "@/components/ui/Sheet";
import { ReportDialog } from "../safety/ReportDialog";
import { Bone } from "@/components/ui/Skeleton";
import { useToasts } from "../toast-context";
import { ReplyDialog } from "./ReplyDialog";
import { ReviewCard, ReviewCardSkeleton } from "./ReviewCard";
import {
  RatingSummary,
  RatingSummarySkeleton,
  reviewCountLabel,
} from "./RatingSummary";
import { Stars } from "./Stars";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export function ReviewsDialog({
  scope,
  designerName,
  open,
  onOpenChange,
}: {
  scope: ReviewScope;
  designerName: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
}) {
  const t = useT();
  const reviews = useReviews(open ? scope : null);
  const { showToast } = useToasts();
  const [replying, setReplying] = useState<Review | null>(null);
  const [reporting, setReporting] = useState<Review | null>(null);
  const { page } = reviews;

  return (
    <>
      <Sheet
        open={open}
        onOpenChange={onOpenChange}
        title={t("Reviews")}
        centered
        size="default"
      >
        <div data-testid="reviews-dialog" className="flex flex-col gap-4">
          {reviews.loading ? (
            <div role="status" aria-busy="true" aria-label={t("Loading")}>
              <RatingSummarySkeleton />
              <ReviewCardSkeleton />
              <ReviewCardSkeleton />
            </div>
          ) : reviews.failed || !page ? (
            <ErrorState
              master
              title={t("Couldn’t load reviews")}
              onRetry={() => void reviews.reload()}
            />
          ) : page.items.length === 0 ? (
            <EmptyState
              context="profile"
              line={t(
                "No reviews yet. They appear after an order is delivered.",
              )}
            />
          ) : (
            <>
              <RatingSummary rating={page.summary} />
              <div className="flex flex-col">
                {page.items.map((review) => (
                  <ReviewCard
                    key={review.id}
                    review={review}
                    designerName={designerName}
                    onReply={setReplying}
                    onReport={setReporting}
                  />
                ))}
              </div>
              <PagedFooter
                hasMore={Boolean(page.next_cursor)}
                loading={reviews.moreBusy}
                failed={reviews.moreFailed}
                onLoadMore={() => void reviews.more()}
                count={page.items.length}
                skeleton={<ReviewCardSkeleton />}
                testId="reviews-footer"
              />
            </>
          )}
        </div>
      </Sheet>
      <ReplyDialog
        review={replying}
        onOpenChange={(next) => {
          if (!next) setReplying(null);
        }}
        onSubmit={async (review, body) => {
          try {
            await reviews.reply(review.id, body);
            setReplying(null);
          } catch {
            showToast({
              kind: "error",
              message: N_("Couldn't send the reply — try again."),
            });
          }
        }}
      />
      {reporting ? (
        <ReportDialog
          open
          onOpenChange={(next) => {
            if (!next) setReporting(null);
          }}
          subject={{ kind: "review", id: reporting.id }}
        />
      ) : null}
    </>
  );
}

/**
 * The row on a profile or a look that opens the reviews: the average, the
 * stars and the count, or "No reviews yet" before the first.
 */
export function ReviewsEntry({
  average,
  count,
  onOpen,
  className,
}: {
  average: number;
  count: number;
  onOpen: () => void;
  className?: string;
}) {
  const t = useT();
  return (
    <Pressable
      type="button"
      data-testid="reviews-entry"
      onClick={onOpen}
      className={`flex min-h-11 cursor-pointer items-center gap-2 rounded-pill px-3 text-body font-medium text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none ${className ?? ""}`}
    >
      {count > 0 ? (
        <>
          <Star size={16} aria-hidden filled className="text-warn" />
          <span className="tnum font-semibold">{average.toFixed(1)}</span>
          <Stars value={average} size={14} className="hidden md:inline-flex" />
          <span className="text-text-2">· {reviewCountLabel(count)}</span>
        </>
      ) : (
        <span className="text-text-2">{t("No reviews yet")}</span>
      )}
    </Pressable>
  );
}

/** The reviews row of a profile or a look, with its dialog. */
export function ReviewsLink({
  scope,
  designerName,
  className,
}: {
  scope: ReviewScope;
  designerName: string;
  className?: string;
}) {
  const t = useT();
  const { page, loading, failed } = useReviews(scope);
  const [open, setOpen] = useState(false);
  if (loading) {
    return (
      <div
        role="status"
        aria-busy="true"
        aria-label={t("Loading")}
        className={`flex min-h-11 items-center px-3 ${className ?? ""}`}
      >
        <Bone className="h-4 w-40 rounded-pill" />
      </div>
    );
  }
  if (failed || !page) return null;
  return (
    <>
      <ReviewsEntry
        average={page.summary.average}
        count={page.summary.count}
        onOpen={() => setOpen(true)}
        className={className}
      />
      <ReviewsDialog
        scope={scope}
        designerName={designerName}
        open={open}
        onOpenChange={setOpen}
      />
    </>
  );
}
