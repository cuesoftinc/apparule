"use client";

// What the live preview says while its camera is not on: one press to ask the
// browser, how to allow a blocked camera, or why there is none. The room keeps
// the host's still meanwhile.
import { Button } from "@/components/ui/Button";
import type { CameraStatus } from "@/controllers/use-camera";
import { useT } from "@/i18n/I18nProvider";

export function CameraNotice({
  status,
  onRequest,
  className,
}: {
  status: CameraStatus;
  onRequest: () => void;
  className?: string;
}) {
  const t = useT();
  if (status === "starting" || status === "on") return null;
  const line = {
    prompt: null,
    denied: t(
      "Camera access is blocked. Click the lock icon in the address bar to allow it.",
    ),
    unavailable: t("Couldn’t open the camera. Close other apps that use it."),
    insecure: t("The camera needs a secure page. Open this page over https."),
  }[status];
  const action =
    status === "prompt"
      ? t("Turn On Camera")
      : status === "insecure"
        ? null
        : t("Try Again");
  return (
    <div data-testid="camera-notice" data-camera={status} className={className}>
      {line ? (
        <p role="status" className="text-caption text-on-media">
          {line}
        </p>
      ) : null}
      {action ? (
        <Button
          kind="secondary"
          size="sm"
          data-testid="camera-request"
          onClick={onRequest}
        >
          {action}
        </Button>
      ) : null}
    </div>
  );
}
