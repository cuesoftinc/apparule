"use client";

// The Photo tab (R59): the shopper wearing the exact look, in the look's 4:5
// box. Making it shows a skeleton of the same box (the previous picture stays
// dimmed under it); every other state is a plain message in the same box with
// one way on. The picture is private: the signed url as given, nothing to
// download or share.
import { useState } from "react";
import { Button } from "@/components/ui/Button";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { pictureOf, type PhotoState } from "@/controllers/try-on-photo-state";
import { TRY_ON_PHOTO_BOX, TRY_ON_PHOTO_FOOT } from "./TryOnLayout";
import { TryOnNoticeCard, type TryOnNoticeCardProps } from "./TryOnNotice";
import { TryOnConsentDialog, TryOnDeleteDialog } from "./TryOnPhotoDialogs";

export const RATE_LIMITED_COPY = "Try again in a few minutes.";

export interface TryOnPhotoProps {
  state: PhotoState;
  onRetry: () => void;
  onAllow: () => Promise<void>;
  onNotNow: () => Promise<void>;
  onDelete: () => Promise<void>;
}

type Notice = Pick<TryOnNoticeCardProps, "title" | "body" | "action">;

function noticeFor(
  state: PhotoState,
  retry: () => void,
  reviewConsent: () => void,
): Notice | null {
  switch (state.kind) {
    case "no_person":
      return {
        title: "Add Your Measurements",
        body: "To show you in this look we need your photo or your measurements. Add them once and every look fits you.",
        action: {
          label: "Take Measurements",
          href: "/dashboard/vault?capture=1",
        },
      };
    case "consent":
      return {
        title: "Use Your Photo?",
        body: "We need your OK before your photo is sent to make this picture.",
        action: { label: "Continue", onClick: reviewConsent },
      };
    case "rate_limited":
      return {
        title: "Too Many Pictures Just Now",
        body: RATE_LIMITED_COPY,
        action: { label: "Try Again", onClick: retry },
      };
    case "failed":
      return {
        title: "Couldn’t Make Your Picture",
        body:
          state.reason === "timeout"
            ? "It is taking longer than usual."
            : state.offline
              ? "You look offline. Check your connection and try again."
              : "Something went wrong. Try again.",
        action: { label: "Try Again", onClick: retry },
      };
    case "deleted":
      return {
        title: "Picture Deleted",
        body: "Your pictures of this look are gone.",
        action: { label: "Make Again", onClick: retry },
      };
    default:
      return null;
  }
}

export function TryOnPhoto({
  state,
  onRetry,
  onAllow,
  onNotNow,
  onDelete,
}: TryOnPhotoProps) {
  const [deleting, setDeleting] = useState(false);
  // A closed question stays closed until the state is entered again.
  const [closedFor, setClosedFor] = useState<PhotoState | null>(null);
  const consentOpen = state.kind === "consent" && closedFor !== state;
  const picture = pictureOf(state);
  const notice = noticeFor(state, onRetry, () => setClosedFor(null));
  const making = state.kind === "idle" || state.kind === "rendering";

  let box;
  if (making) {
    box = (
      <div className="relative size-full">
        {picture ? (
          // eslint-disable-next-line @next/next/no-img-element -- a private signed url, drawn as given
          <img
            src={picture.imageUrl}
            alt=""
            draggable={false}
            data-testid="try-on-photo-previous"
            className="absolute inset-0 size-full rounded-card object-cover opacity-40"
          />
        ) : null}
        <SkeletonBlock
          className={`absolute inset-0 rounded-card ${picture ? "opacity-70" : ""}`}
        />
        <p
          role="status"
          data-testid="try-on-photo-message"
          className="absolute inset-0 grid place-items-center px-6 text-center text-body font-semibold text-text"
        >
          Rendering…
        </p>
      </div>
    );
  } else if (state.kind === "ready") {
    box = (
      // eslint-disable-next-line @next/next/no-img-element -- a private signed url, drawn as given
      <img
        src={state.picture.imageUrl}
        alt="You wearing this look"
        draggable={false}
        data-testid="try-on-photo-picture"
        className="size-full rounded-card object-cover"
      />
    );
  } else if (notice) {
    box = (
      <TryOnNoticeCard
        {...notice}
        boxClassName="size-full"
        testId="try-on-photo-notice"
      />
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <div
        data-testid="try-on-photo-box"
        className={`${TRY_ON_PHOTO_BOX} mx-auto`}
      >
        {box}
      </div>
      <div className={`${TRY_ON_PHOTO_FOOT} flex flex-col gap-2`}>
        {making ? (
          <p className="text-body text-text-2">
            Making your picture, about 20 seconds
          </p>
        ) : state.kind === "ready" ? (
          <>
            <p className="text-body text-text-2">
              <span className="font-semibold text-text">Realistic preview</span>
              {" · "}This picture is generated. Judge the fit in 3D.
            </p>
            <Button
              kind="quiet-danger"
              size="sm"
              className="w-fit"
              onClick={() => setDeleting(true)}
            >
              Delete This Picture
            </Button>
          </>
        ) : null}
      </div>
      <TryOnConsentDialog
        open={consentOpen}
        onAllow={onAllow}
        onNotNow={onNotNow}
        onClose={() => setClosedFor(state)}
      />
      <TryOnDeleteDialog
        open={deleting}
        onOpenChange={setDeleting}
        onConfirm={onDelete}
      />
    </div>
  );
}
