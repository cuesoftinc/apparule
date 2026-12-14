"use client";

// Posting dialog of the story and Reel creators (Figma "Posting", "Posting ·
// Loading", "Posting · Error", "Posting · No Access"): the picture, the
// progress row, the note and Done. A refusal is "Not Accepted"; a closed door
// or a limit is the lock message.
import { Button } from "@/components/ui/Button";
import type { PostJob } from "@/controllers/use-posting-job";
import { Sheet } from "@/components/ui/Sheet";
import { EmptyState } from "@/components/ui/EmptyState";
import { Lock } from "@/components/icons";
import { NotAcceptedBody, PostingRow } from "./PostingParts";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const SUBJECT = {
  story: {
    noun: "story",
    title: N_("Your story"),
    media: "photo",
    gone: "Stories",
  },
  reel: { noun: "Reel", title: N_("Your Reel"), media: "video", gone: "Reels" },
} as const;

export function PostingDialog({
  job,
  preview,
  thumb,
  mediaKind,
  onDone,
  onDismiss,
  onCancel,
  onTryAgain,
  onReview,
  onReplace,
  onHome,
}: {
  job: PostJob;
  /** The big picture over the progress row. */
  preview: string | null;
  thumb: string | null;
  mediaKind: "photo" | "video";
  /** Leave the screen; the post carries on. */
  onDone: () => void;
  /** Close a refusal or a failure: back to the form it came from. */
  onDismiss: () => void;
  onCancel: () => void;
  onTryAgain: () => void;
  onReview: () => void;
  onReplace: () => void;
  onHome: () => void;
}) {
  const t = useT();
  const subject = SUBJECT[job.kind];
  const media =
    job.kind === "story"
      ? mediaKind === "video"
        ? "video"
        : "photo"
      : "video";

  if (job.phase === "refused") {
    return (
      <Sheet
        centered
        bare
        open
        onOpenChange={(open) => {
          if (!open) onDismiss();
        }}
        title={t("Not Accepted")}
        testId="posting-dialog"
      >
        <NotAcceptedBody
          thumb={thumb}
          subject={subject.noun}
          media={media}
          message={job.message ?? ""}
          canAppeal={job.appealToken !== null}
          review={job.review}
          replaceLabel={
            job.kind === "story" ? t("Choose Another") : t("Choose Another")
          }
          onReview={onReview}
          onReplace={onReplace}
          onTryAgain={onTryAgain}
        />
      </Sheet>
    );
  }

  if (job.phase === "gone") {
    return (
      <Sheet
        centered
        bare
        open
        onOpenChange={(open) => {
          if (!open) onDone();
        }}
        title={t("Posting")}
        testId="posting-dialog"
      >
        <EmptyState
          context="notice"
          role="status"
          icon={Lock}
          tonal
          title={t("{gone} are not available", { gone: t(subject.gone) })}
          line={
            job.limitHit
              ? job.kind === "story"
                ? t("You’ve reached today’s limit of 30 stories.")
                : t("You’ve reached today’s limit of posts.")
              : t("Try again in a moment, or check your account.")
          }
          ctaLabel={t("Back to Home")}
          onCta={onHome}
        />
      </Sheet>
    );
  }

  const failed = job.phase === "failed";
  return (
    <Sheet
      centered
      bare
      open
      onOpenChange={(open) => {
        if (!open) (failed ? onDismiss : onDone)();
      }}
      title={t("Posting")}
      testId="posting-dialog"
      busy={!failed}
    >
      <div
        data-state={failed ? "failed" : job.phase}
        className="flex flex-col pb-4"
      >
        <div className="flex justify-center px-4 pt-4">
          <span
            aria-hidden
            className="h-[146px] w-[116px] overflow-hidden rounded-sm bg-raised"
          >
            {preview ? (
              // eslint-disable-next-line @next/next/no-img-element -- a local blob URL
              <img
                data-image-size="local"
                src={preview}
                alt=""
                className="size-full object-cover"
              />
            ) : null}
          </span>
        </div>
        <PostingRow
          thumb={thumb}
          title={subject.title}
          phase={
            job.phase === "failed"
              ? "failed"
              : job.phase === "checking" || job.phase === "starting"
                ? job.phase
                : "uploading"
          }
          fraction={job.fraction}
          error={t("Couldn’t process this {media}", { media: media })}
          cancelLabel={t("Cancel Upload")}
          onCancel={onCancel}
          onTryAgain={onTryAgain}
        />
        {failed ? (
          <p role="alert" className="px-4 text-center text-micro text-error">
            {job.message && job.message !== ""
              ? job.message
              : t(
                  "Your {noun} was saved as a draft. Try again when you are back online.",
                  { noun: t(subject.noun) },
                )}
          </p>
        ) : (
          <p className="px-4 text-center text-micro text-text-2">
            {t("You can leave this screen. We will tell you when it is live.")}
          </p>
        )}
        <div className="px-4 pt-4">
          {failed ? (
            <Button className="w-full" onClick={onTryAgain}>
              {t("Try Again")}
            </Button>
          ) : (
            <Button kind="secondary" className="w-full" onClick={onDone}>
              {t("Done")}
            </Button>
          )}
        </div>
      </div>
    </Sheet>
  );
}
