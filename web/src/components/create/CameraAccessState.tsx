"use client";

// The creator dialog while the camera cannot be used (not asked yet, blocked,
// busy, an insecure page): what is wrong in plain words, the one press that
// asks the browser, and always an upload from the device, so a story or a
// Reel can be made without a camera. Where the browser blocked the camera it
// says how to allow it in the site settings behind the lock icon.
import { Button } from "@/components/ui/Button";
import { FileInput } from "@/components/ui/Input";
import type { CameraStatus } from "@/controllers/use-creator-camera";
import type { CapturedMedia } from "@/controllers/use-creator-camera";
import { pickerAccept, readPicked } from "@/lib/picked-media";
import { useT } from "@/i18n/I18nProvider";
import clsx from "clsx";
import { useRef } from "react";
import { EmptyState } from "@/components/ui/EmptyState";
import { ErrorState } from "@/components/ui/ErrorState";
import { Camera } from "@/components/icons";

/** The two buttons stack at one width. */
const STACKED = "w-full max-w-[290px]";

type NoCamera = Exclude<CameraStatus, "starting" | "ready">;

export function CameraAccessState({
  status,
  videoAvailable,
  limitNote,
  onRequest,
  onPicked,
  onPickError,
}: {
  status: NoCamera;
  /** False where the deployment takes no clips. */
  videoAvailable: boolean;
  /** A line about the last pick (a clip over the limit). */
  limitNote: string | null;
  onRequest: () => void;
  onPicked: (media: CapturedMedia) => void;
  onPickError: (kind: "photo" | "video") => void;
}) {
  const t = useT();
  const input = useRef<HTMLInputElement>(null);
  const copy = {
    prompt: {
      title: t("Turn on your camera"),
      body: t(
        "Allow camera and microphone access to take a photo or record a clip, or upload one from your device.",
      ),
      action: t("Turn On Camera"),
    },
    denied: {
      title: t("Camera access is blocked"),
      body: t(
        "Click the lock icon in the address bar, allow Camera and Microphone for this site, then try again.",
      ),
      action: t("Try Again"),
    },
    unavailable: {
      title: t("Couldn’t open the camera"),
      body: t("Close other apps that use the camera and try again."),
      action: t("Try Again"),
    },
    insecure: {
      title: t("The camera needs a secure page"),
      body: t(
        "Open this page over https to use the camera, or upload a photo or clip from your device.",
      ),
      action: undefined,
    },
  } as const;
  const shown = copy[status];
  const failed = status === "unavailable" || status === "insecure";
  const more = (
    <>
      <Button
        kind={shown.action ? "secondary" : "primary"}
        size="sm"
        className={clsx("mt-2 min-w-40", STACKED)}
        data-testid="camera-upload"
        onClick={() => input.current?.click()}
      >
        {t("Upload From Your Device")}
      </Button>
      {limitNote ? (
        <p
          role="status"
          data-testid="camera-upload-note"
          className="max-w-[290px] text-caption text-text-2"
        >
          {limitNote}
        </p>
      ) : null}
      <FileInput
        ref={input}
        accept={pickerAccept(videoAvailable)}
        data-testid="creator-gallery-input"
        onChange={async (event) => {
          const file = event.target.files?.[0];
          event.target.value = "";
          if (!file) return;
          const picked = await readPicked(file, videoAvailable);
          if ("media" in picked) onPicked(picked.media);
          else onPickError(picked.failed);
        }}
      />
    </>
  );
  return failed ? (
    <ErrorState
      title={shown.title}
      body={shown.body}
      onRetry={shown.action ? onRequest : undefined}
      retryTestId="camera-request"
    >
      {more}
    </ErrorState>
  ) : (
    <EmptyState
      context="notice"
      role="status"
      icon={Camera}
      title={shown.title}
      line={shown.body}
      ctaLabel={shown.action}
      onCta={onRequest}
      ctaTestId="camera-request"
      tonal={status === "denied"}
    >
      {more}
    </EmptyState>
  );
}
