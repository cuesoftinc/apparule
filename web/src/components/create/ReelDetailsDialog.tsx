"use client";

// Reel Creator details (Figma "New Reel", its Loading, Error and No Access
// frames): the trim bar, the cover, the caption, the tagged look with its
// price, the rules note and Post Reel. Designers only.
import { CircleAlert } from "lucide-react";
import { Button } from "@/components/ui/Button";
import { Skeleton } from "@/components/ui/Skeleton";
import { currencySymbol, formatMoney } from "@/lib/format";
import type { OwnLook } from "@/controllers/use-own-looks";
import { CoverPicker } from "./CoverPicker";
import { CreatorDialog } from "./CreatorDialog";
import { CreatorState } from "./CreatorState";
import { DialogField, LineArea, LineInput } from "./fields";
import { LIMITS, REEL_CAPTION_MAX, type Trim } from "@/lib/creator-limits";
import { TrimBar } from "./TrimBar";
import { useT } from "@/i18n/I18nProvider";

export function ReelDetailsDialog({
  loading,
  designer,
  clipMs,
  trim,
  frames,
  cover,
  uploadedCover,
  caption,
  look,
  checkFailed,
  onTrim,
  onCover,
  onUploadCover,
  onCaption,
  onTagLook,
  onPost,
  onBecomeDesigner,
  onClose,
}: {
  loading: boolean;
  designer: boolean;
  clipMs: number;
  trim: Trim;
  frames: string[];
  cover: number;
  uploadedCover: string | null;
  caption: string;
  look: OwnLook | null;
  /** The last post was refused or never reached the check. */
  checkFailed: boolean;
  onTrim: (trim: Trim) => void;
  onCover: (index: number) => void;
  onUploadCover: (file: File) => void;
  onCaption: (caption: string) => void;
  onTagLook: () => void;
  onPost: () => void;
  onBecomeDesigner: () => void;
  onClose: () => void;
}) {
  const t = useT();
  const close = (open: boolean) => {
    if (!open) onClose();
  };

  if (!designer) {
    return (
      <CreatorDialog
        open
        onOpenChange={close}
        title={t("New Reel")}
        testId="reel-details"
      >
        <CreatorState
          kind="locked"
          state="reel-no-access"
          className="py-12"
          title={t("Reels are for designers")}
          body={t("Become a designer to post Reels and tag your looks.")}
          actionLabel={t("Become a Designer")}
          actionHref="/dashboard/designer/onboarding"
          onAction={onBecomeDesigner}
        />
      </CreatorDialog>
    );
  }

  if (loading) {
    return (
      <CreatorDialog
        open
        onOpenChange={close}
        title={t("New Reel")}
        testId="reel-details"
        busy
      >
        <div
          aria-busy="true"
          data-state="loading"
          className="flex flex-col gap-3 p-4"
        >
          <Skeleton kind="line" className="h-[54px]! rounded-card!" />
          <Skeleton kind="line" className="h-[86px]! rounded-card!" />
          <Skeleton kind="line" className="mx-auto h-3! w-20! rounded-pill!" />
          <Skeleton kind="line" className="h-[50px]! rounded-card!" />
          <Skeleton kind="line" className="mx-auto h-3! w-20! rounded-pill!" />
          <Skeleton kind="line" className="h-[50px]! rounded-card!" />
          <Skeleton kind="line" className="mx-auto h-3! w-20! rounded-pill!" />
          <Skeleton kind="line" className="h-[50px]! rounded-card!" />
        </div>
      </CreatorDialog>
    );
  }

  const kept = trim.endMs - trim.startMs;
  const tooShort = kept < LIMITS.reel.minMs;
  return (
    <CreatorDialog
      open
      onOpenChange={close}
      title={t("New Reel")}
      testId="reel-details"
    >
      <div
        data-state={checkFailed ? "error" : "ready"}
        className="flex flex-col"
      >
        {checkFailed ? (
          <div
            role="alert"
            className="mx-4 flex items-center gap-3 border-b border-border py-3"
          >
            <CircleAlert
              size={22}
              className="shrink-0 text-error"
              aria-hidden
            />
            <div className="flex min-w-0 flex-col">
              <span className="text-body font-semibold text-text">
                {t("Couldn’t check this Reel")}
              </span>
              <span className="text-micro text-text-2">
                {t("Check your connection and post it again.")}
              </span>
            </div>
          </div>
        ) : null}
        <div className="flex flex-col gap-4 p-4">
          {/* the trim bar and cover row span the field column, one right
              edge with Caption and the rest */}
          <div className="flex flex-col gap-4">
            <TrimBar
              clipMs={clipMs}
              trim={trim}
              frames={frames}
              minMs={LIMITS.reel.minMs}
              maxMs={LIMITS.reel.maxMs}
              onChange={onTrim}
            />
            {tooShort ? (
              <p role="alert" className="text-micro text-error">
                {t("Reels are at least 3 seconds")}
              </p>
            ) : null}
            <CoverPicker
              frames={frames.length > 0 ? pickFour(frames) : []}
              selected={cover}
              uploaded={uploadedCover}
              onSelect={onCover}
              onUpload={onUploadCover}
            />
          </div>
          <LineArea
            label={t("Caption")}
            value={caption}
            maxLength={REEL_CAPTION_MAX}
            onChange={(event) => onCaption(event.target.value)}
            counter={t("{count} of {max} characters", {
              count: caption.length,
              max: REEL_CAPTION_MAX,
            })}
            fieldClassName="min-h-11"
          />
          <DialogField
            label={t("Tagged Look")}
            value={look?.title ?? null}
            placeholder={t("Choose a look")}
            onOpen={onTagLook}
            fieldClassName="h-11"
          />
          <LineInput
            label={t("Price")}
            prefix={look?.priceMinor != null ? symbolOf(look) : undefined}
            value={look?.priceMinor != null ? amountOf(look) : ""}
            placeholder="—"
            readOnly
            disabled={look === null}
            helper={t("Buyers also see it in their own currency.")}
            fieldClassName="h-11"
          />
          <div className="flex flex-col gap-3 pt-1">
            <p className="text-center text-micro text-text-2">
              {t("Your Reel is checked against our rules before it goes live.")}
            </p>
            <Button
              className="h-[50px] w-full"
              disabled={tooShort}
              onClick={onPost}
              data-testid="reel-post"
            >
              {checkFailed ? t("Try Again") : t("Post Reel")}
            </Button>
          </div>
        </div>
      </div>
    </CreatorDialog>
  );
}

/** Four frames spread over the row, for the cover picker. */
function pickFour(frames: string[]): string[] {
  if (frames.length <= 4) return frames;
  return [0, 1, 2, 3].map((i) => frames[Math.floor((i * frames.length) / 4)]!);
}

function symbolOf(look: OwnLook): string {
  return currencySymbol(look.currency);
}

function amountOf(look: OwnLook): string {
  const text = formatMoney(look.priceMinor ?? 0, look.currency);
  return text.slice(symbolOf(look).length).replace(/^[\s\u00a0]+/, "");
}
