"use client";

// The Photo tab (R59): the shopper wearing the exact look, in the look's 4:5
// box. Making it shows a skeleton of the same box (the previous picture stays
// dimmed under it); every other state is a plain message in the same box with
// one way on. The picture is private: the signed url as given, nothing to
// download or share.
import { useState } from "react";
import { BodyChoiceOptions } from "@/components/body-choice/BodyChoiceOptions";
import { Button } from "@/components/ui/Button";
import type { BodyChoice } from "@/models/entities/account";
import { useT } from "@/i18n/I18nProvider";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { pictureOf, type PhotoState } from "@/controllers/try-on-photo-state";
import { TRY_ON_PHOTO_BOX, TRY_ON_PHOTO_FOOT } from "./TryOnLayout";
import { TryOnNoticeCard, type TryOnNoticeCardProps } from "./TryOnNotice";
import {
  CONSENT_COPY,
  DELETE_COPY,
  TryOnConsentDialog,
  TryOnDeleteDialog,
} from "./TryOnPhotoDialogs";
import { tNow, N_ } from "@/i18n/marker";
import { isDayLimit, limitNoticeCopy } from "@/controllers/render-limit";

export const RATE_LIMITED_COPY = N_("Try again in a few minutes.");

/** The words and boxes that differ between the Try On picture and the Measure portrait. */
export interface PhotoCopy {
  alt: string;
  note: string;
  deletedBody: string;
  consentTitle: string;
  consentBody: string;
  deleteBody: string;
}

export const TRY_ON_PHOTO_COPY: PhotoCopy = {
  alt: N_("You wearing this look"),
  note: N_("This picture is generated. Judge the fit in 3D."),
  deletedBody: N_("Your pictures of this look are gone."),
  consentTitle: N_("Use Your Photo for Try On"),
  consentBody: CONSENT_COPY,
  deleteBody: DELETE_COPY,
};

export interface TryOnPhotoProps {
  state: PhotoState;
  copy?: PhotoCopy;
  /** The picture's box; the look's 4:5 portrait by default. */
  boxClassName?: string;
  /** The picture's fit inside the box. */
  imageClassName?: string;
  /** The lines under the picture. */
  footClassName?: string;
  onRetry: () => void;
  onAllow: () => Promise<void>;
  onNotNow: () => Promise<void>;
  onDelete: () => Promise<void>;
  /** The Measure portrait's answer to Which Body Should We Show?: saves the body and asks again. */
  onChooseBody?: (choice: BodyChoice) => Promise<void>;
}

/** Woman or Man before a portrait is made for an account that never chose its body. */
function BodyChoiceAsk({
  onChoose,
}: {
  onChoose: (choice: BodyChoice) => Promise<void>;
}) {
  const t = useT();
  const [saving, setSaving] = useState<BodyChoice | null>(null);
  const [failed, setFailed] = useState(false);
  const choose = async (choice: BodyChoice) => {
    if (saving) return;
    setSaving(choice);
    setFailed(false);
    try {
      await onChoose(choice);
    } catch {
      setFailed(true);
      setSaving(null);
    }
  };
  return (
    <div
      data-testid="try-on-photo-body-choice"
      className="flex size-full flex-col justify-center gap-3 rounded-card border border-border bg-bg-elev px-6 py-8"
    >
      <h2 className="text-center font-display text-body-lg font-bold text-text">
        {t("measurePortraitBodyChoiceTitle")}
      </h2>
      <p className="text-center text-body text-text-2">
        {t("measurePortraitBodyChoiceBody")}
      </p>
      <BodyChoiceOptions
        selected={saving}
        choices={PORTRAIT_BODY_CHOICES}
        onChange={(choice) => void choose(choice)}
        disabled={saving !== null}
      />
      {failed ? (
        <p role="alert" className="text-center text-caption text-error">
          {t("Couldn't save your body")}
        </p>
      ) : null}
    </div>
  );
}

const PORTRAIT_BODY_CHOICES: readonly BodyChoice[] = ["women", "men"];

type Notice = Pick<TryOnNoticeCardProps, "title" | "body" | "action">;

function noticeFor(
  state: PhotoState,
  copy: PhotoCopy,
  retry: () => void,
  reviewConsent: () => void,
): Notice | null {
  switch (state.kind) {
    case "no_person":
      if (state.next === "choose_look") {
        return {
          title: N_("Pick Your Skin Tone"),
          body: N_(
            "Your body is built from your measurements. Pick the skin tone closest to yours so this look can be shown on you.",
          ),
          action: {
            label: N_("Pick Skin Tone"),
            href: "/dashboard/measure#skin-tone",
          },
        };
      }
      return {
        title: N_("Add Your Measurements"),
        body: N_(
          "To show you in this look we need your photo or your measurements. Add them once and every look fits you.",
        ),
        action: {
          label: N_("Take Measurements"),
          href: "/dashboard/vault?capture=1",
        },
      };
    case "consent":
      return {
        title: N_("Use Your Photo?"),
        body: N_(
          "We need your OK before your photo is sent to make this picture.",
        ),
        action: { label: N_("Continue"), onClick: reviewConsent },
      };
    case "rate_limited":
      return {
        title: isDayLimit(state.limit)
          ? N_("Daily Limit Reached")
          : N_("Too Many Pictures Just Now"),
        body: limitNoticeCopy(state.limit),
        // The 24-hour cap does not lift by asking again; the reset time above says when.
        action: isDayLimit(state.limit)
          ? undefined
          : { label: N_("Try Again"), onClick: retry },
      };
    case "unavailable":
      return {
        title: N_("Photo Try On Is Unavailable Right Now"),
        body: N_("Try again later."),
        action: { label: N_("Try Again"), onClick: retry },
      };
    case "failed":
      return {
        title: N_("Couldn’t Make Your Picture"),
        body:
          state.reason === "timeout"
            ? tNow("It is taking longer than usual.")
            : state.offline
              ? tNow("You look offline. Check your connection and try again.")
              : tNow("Something went wrong. Try again."),
        action: { label: N_("Try Again"), onClick: retry },
      };
    case "deleted":
      return {
        title: N_("Picture Deleted"),
        body: copy.deletedBody,
        action: { label: N_("Make Again"), onClick: retry },
      };
    default:
      return null;
  }
}

export function TryOnPhoto({
  state,
  copy = TRY_ON_PHOTO_COPY,
  boxClassName = `${TRY_ON_PHOTO_BOX} mx-auto`,
  imageClassName = "object-cover",
  footClassName = TRY_ON_PHOTO_FOOT,
  onRetry,
  onAllow,
  onNotNow,
  onDelete,
  onChooseBody,
}: TryOnPhotoProps) {
  const [deleting, setDeleting] = useState(false);
  // A closed question stays closed until the state is entered again.
  const [closedFor, setClosedFor] = useState<PhotoState | null>(null);
  const consentOpen = state.kind === "consent" && closedFor !== state;
  const picture = pictureOf(state);
  const notice = noticeFor(state, copy, onRetry, () => setClosedFor(null));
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
            width={768}
            height={1152}
            decoding="async"
            draggable={false}
            data-testid="try-on-photo-previous"
            className={`absolute inset-0 size-full rounded-card opacity-40 ${imageClassName}`}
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
          {tNow("Rendering…")}
        </p>
      </div>
    );
  } else if (state.kind === "ready") {
    box = (
      // eslint-disable-next-line @next/next/no-img-element -- a private signed url, drawn as given
      <img
        src={state.picture.imageUrl}
        alt={copy.alt}
        width={768}
        height={1152}
        decoding="async"
        draggable={false}
        data-testid="try-on-photo-picture"
        className={`size-full rounded-card ${imageClassName}`}
      />
    );
  } else if (state.kind === "body_choice" && onChooseBody) {
    box = <BodyChoiceAsk onChoose={onChooseBody} />;
  } else if (notice) {
    box = (
      <TryOnNoticeCard
        {...notice}
        boxClassName="size-full py-8"
        testId="try-on-photo-notice"
      />
    );
  }

  return (
    <div className="flex flex-col gap-4">
      <div data-testid="try-on-photo-box" className={boxClassName}>
        {box}
      </div>
      <div
        className={`${making || state.kind === "ready" ? footClassName : ""} flex flex-col gap-2 empty:hidden`}
      >
        {making ? (
          <p className="text-body text-text-2">
            {tNow("Making your picture, up to five minutes")}
          </p>
        ) : state.kind === "ready" ? (
          <>
            <p className="text-body text-text-2">
              <span className="font-semibold text-text">
                {tNow("Realistic preview")}
              </span>
              {" · "}
              {copy.note}
            </p>
            <Button
              kind="quietDanger"
              size="sm"
              className="w-fit"
              onClick={() => setDeleting(true)}
            >
              {tNow("Delete This Picture")}
            </Button>
          </>
        ) : null}
      </div>
      <TryOnConsentDialog
        open={consentOpen}
        title={copy.consentTitle}
        body={copy.consentBody}
        onAllow={onAllow}
        onNotNow={onNotNow}
        onClose={() => setClosedFor(state)}
      />
      <TryOnDeleteDialog
        open={deleting}
        onOpenChange={setDeleting}
        body={copy.deleteBody}
        onConfirm={onDelete}
      />
    </div>
  );
}
