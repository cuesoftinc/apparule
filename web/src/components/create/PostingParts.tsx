"use client";

// The parts of the posting dialogs (Figma "Posting", "Publishing" and "Not
// Accepted"): the progress row with its thumbnail, stage text and bar, and the
// refusal body with its review and replace buttons.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { X } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { SAFETY_STARTING_LINE } from "@/models/repositories/upload";
import { useT } from "@/i18n/I18nProvider";

export type PostingPhase = "uploading" | "starting" | "checking" | "failed";

/** One posting: a thumbnail, what it is, how far it got, and cancel. */
export function PostingRow({
  thumb,
  title,
  phase,
  fraction,
  error,
  cancelLabel,
  onCancel,
  onTryAgain,
}: {
  thumb: string | null;
  title: string;
  phase: PostingPhase;
  /** 0 to 1 while uploading. */
  fraction: number;
  /** The red line of a failed posting. */
  error?: string;
  cancelLabel: string;
  onCancel: () => void;
  onTryAgain: () => void;
}) {
  const t = useT();
  const percent = Math.round(fraction * 100);
  const failed = phase === "failed";
  return (
    <div
      data-testid="posting-row"
      data-phase={phase}
      className="flex items-center gap-3 px-4 py-4 md:px-8"
    >
      <span
        aria-hidden
        className="h-[70px] w-14 shrink-0 overflow-hidden rounded-[8px] bg-raised"
      >
        {thumb ? (
          // eslint-disable-next-line @next/next/no-img-element -- a local blob URL
          <img src={thumb} alt="" className="size-full object-cover" />
        ) : null}
      </span>
      <div className="flex min-w-0 flex-1 flex-col gap-1">
        <span className="text-body font-semibold text-text">{title}</span>
        {failed ? (
          <span role="alert" className="text-micro text-error">
            {error}
          </span>
        ) : (
          <>
            <span className="tnum text-micro text-text-2">
              {phase === "uploading"
                ? t("Uploading · {percent}%", { percent: percent })
                : phase === "starting"
                  ? SAFETY_STARTING_LINE
                  : t("Checking it follows our rules")}
            </span>
            <span
              role="progressbar"
              aria-label={
                phase === "uploading" ? t("Upload progress") : t("Check")
              }
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={phase === "uploading" ? percent : undefined}
              className="relative block h-1 w-full overflow-hidden rounded-pill bg-border"
            >
              <span
                data-testid="posting-bar"
                className={clsx(
                  "absolute inset-y-0 start-0 rounded-pill bg-accent",
                  (phase === "checking" || phase === "starting") &&
                    "w-[43%] animate-[checking_1.4s_ease-in-out_infinite] motion-reduce:animate-none",
                  phase === "uploading" &&
                    "transition-[width] duration-120 ease-standard motion-reduce:transition-none",
                )}
                style={
                  phase === "uploading" ? { width: `${percent}%` } : undefined
                }
              />
            </span>
          </>
        )}
      </div>
      {failed ? (
        <Pressable
          type="button"
          onClick={onTryAgain}
          className="inline-flex h-8 shrink-0 cursor-pointer items-center rounded-pill border border-border bg-bg-elev px-3 text-micro font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          {t("Try Again")}
        </Pressable>
      ) : (
        <Pressable
          type="button"
          aria-label={cancelLabel}
          onClick={onCancel}
          className="grid size-11 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          <X size={22} aria-hidden />
        </Pressable>
      )}
    </div>
  );
}

/** The refusal of the upload gate: why, then review or replace. */
export function NotAcceptedBody({
  thumb,
  subject,
  media,
  message,
  canAppeal,
  review,
  replaceLabel,
  onReview,
  onReplace,
  onTryAgain,
}: {
  thumb: string | null;
  /** "post", "story" or "Reel". */
  subject: string;
  /** "photo" or "video". */
  media: string;
  message: string;
  canAppeal: boolean;
  review: "idle" | "asking" | "sent" | "failed";
  replaceLabel: string;
  onReview: () => void;
  onReplace: () => void;
  onTryAgain: () => void;
}) {
  const t = useT();
  return (
    <div data-testid="not-accepted" className="flex flex-col pb-4">
      <div className="flex items-center gap-3 px-4 py-4 md:px-8">
        <span
          aria-hidden
          className="h-[70px] w-14 shrink-0 overflow-hidden rounded-[8px] bg-raised"
        >
          {thumb ? (
            // eslint-disable-next-line @next/next/no-img-element -- a local blob URL
            <img src={thumb} alt="" className="size-full object-cover" />
          ) : null}
        </span>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <span className="text-body font-semibold text-text">
            {t("This")} {subject} {t("was not accepted")}
          </span>
          <span className="text-micro text-error">
            {t("Couldn’t process this")} {media}
          </span>
        </div>
        <Pressable
          type="button"
          onClick={onTryAgain}
          className="inline-flex h-8 shrink-0 cursor-pointer items-center rounded-pill border border-border bg-bg-elev px-3 text-micro font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          {t("Try Again")}
        </Pressable>
      </div>
      <p className="px-4 text-body text-text-2 ">{message}</p>
      {review === "sent" ? (
        <p className="px-4 pt-2 text-micro text-text-2 ">
          {t("Sent for review.")} {replaceLabel} {t("to carry on.")}
        </p>
      ) : null}
      {review === "failed" ? (
        <p role="alert" className="px-4 pt-2 text-micro text-error ">
          {t("Couldn’t send it. Try again.")}
        </p>
      ) : null}
      <div className="flex gap-3 px-4 pt-4 ">
        {canAppeal && review !== "sent" ? (
          <Button
            kind="tonal"
            className="flex-1"
            loading={review === "asking"}
            onClick={onReview}
          >
            {t("Ask for Review")}
          </Button>
        ) : null}
        <Button className="flex-1" onClick={onReplace}>
          {replaceLabel}
        </Button>
      </div>
    </div>
  );
}
