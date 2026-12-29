"use client";

// Figma file A, Web pages 07 "Upload Two Photos": the two pose tiles, the
// quality-check rows after a check, Cancel and Measure Me.
import { Check, CircleAlert } from "@/components/icons";
import clsx from "clsx";
import { useEffect } from "react";
import { warmUploadGate } from "@/models/repositories/upload";
import type { CapturePose, QcFailure } from "@/controllers/use-capture";
import { Button } from "@/components/ui/Button";
import { PoseDropzone } from "./PoseDropzone";
import { qcRows } from "./qc-rows";
import { useT } from "@/i18n/I18nProvider";
import { Sheet } from "@/components/ui/Sheet";

export interface PickedPhoto {
  file: File;
  previewUrl: string;
}

export interface UploadPhotosDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  photos: Record<CapturePose, PickedPhoto | null>;
  /** Poses a rejected file marked as failed (type or size). */
  rejected: Record<CapturePose, boolean>;
  /** Poses whose photo was too dark to measure. */
  dark?: Record<CapturePose, boolean>;
  qcFailure: QcFailure | null;
  onFile: (pose: CapturePose, file: File) => void;
  onRemove: (pose: CapturePose) => void;
  onMeasure: () => void;
  /** Typing the measurements, offered beside every retake. */
  onEnterManually: () => void;
  /** A designer capturing for a client: the copy names the client. */
  clientName?: string;
}

export function UploadPhotosDialog({
  open,
  onOpenChange,
  photos,
  rejected,
  dark = { front: false, side: false },
  qcFailure,
  onFile,
  onRemove,
  onMeasure,
  onEnterManually,
  clientName,
}: UploadPhotosDialogProps) {
  const t = useT();
  // Wake the safety check once the dialog opens; never waited for.
  useEffect(() => {
    if (open) warmUploadGate();
  }, [open]);
  const failedPoses = qcFailure?.poses ?? [];
  const ready =
    photos.front !== null &&
    photos.side !== null &&
    !rejected.front &&
    !rejected.side &&
    !dark.front &&
    !dark.side &&
    failedPoses.length === 0;
  const rows = qcFailure ? qcRows(qcFailure, clientName) : [];

  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      title={t("Upload Two Photos")}
      size="lg"
      fullOnPhone
      testId="upload-photos-dialog"
    >
      <div className="flex min-h-full flex-col gap-4 p-4">
        {rows.length === 0 ? (
          <p className="text-body text-text-2">
            {clientName
              ? t(
                  "Have {clientName} stand 2 to 3 metres from the camera in fitted clothes, arms slightly away from their body. Upload one photo from the front and one from the side. They keep their clothes on — a photo that shows nudity can't be used.",
                  { clientName: clientName },
                )
              : t(
                  "Stand 2 to 3 metres from the camera in fitted clothes, arms slightly away from your body. Upload one photo from the front and one from the side. Keep your clothes on — a photo that shows nudity can't be used.",
                )}
          </p>
        ) : null}
        <div className="grid grid-cols-2 gap-4">
          {(["front", "side"] as const).map((pose) => (
            <PoseDropzone
              key={pose}
              pose={pose}
              previewUrl={photos[pose]?.previewUrl ?? null}
              failed={
                rejected[pose] || dark[pose] || failedPoses.includes(pose)
              }
              fileRejected={rejected[pose]}
              tooDark={dark[pose]}
              onFile={(file) => onFile(pose, file)}
              onRemove={() => onRemove(pose)}
            />
          ))}
        </div>
        {rows.length > 0 ? (
          <ul className="flex flex-col" data-testid="qc-rows">
            {rows.map((row) => (
              <li
                key={row.key}
                className="flex items-start gap-3 border-t border-border py-3"
              >
                <span
                  aria-hidden
                  className={clsx(
                    "mt-0.5 grid size-8 shrink-0 place-items-center rounded-pill",
                    row.status === "pass"
                      ? "bg-fits-tint text-success"
                      : "bg-warn/14 text-warn",
                  )}
                >
                  {row.status === "pass" ? (
                    <Check size={16} />
                  ) : (
                    <CircleAlert size={16} />
                  )}
                </span>
                <div className="flex min-w-0 flex-1 flex-col">
                  <span className="text-body font-semibold text-text">
                    {row.title}
                  </span>
                  {row.detail ? (
                    <span className="text-caption text-text-2">
                      {row.detail}
                    </span>
                  ) : null}
                </div>
                <span className="shrink-0 text-caption text-text-2">
                  {row.trailing}
                </span>
              </li>
            ))}
          </ul>
        ) : null}
        {rows.length > 0 ? (
          <Button
            kind="ghost"
            onClick={onEnterManually}
            data-testid="refused-type-instead"
          >
            {clientName
              ? t("Type their measurements instead")
              : t("Type your measurements instead")}
          </Button>
        ) : null}
        <div className="mt-auto grid grid-cols-2 gap-4 max-md:pb-[env(safe-area-inset-bottom)]">
          <Button kind="secondary" onClick={() => onOpenChange(false)}>
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            disabled={!ready}
            onClick={onMeasure}
            data-testid="measure-me"
          >
            {t("Measure Me")}
          </Button>
        </div>
      </div>
    </Sheet>
  );
}
