"use client";

// Progress and failure cards of Figma file A, Web pages 07: "Checking Your
// Photos" while the pipeline reads them, and the upload error with Try Again.
import { CircleAlert } from "lucide-react";
import { useEffect, useState } from "react";
import { DialogAction } from "./DialogAction";
import { VaultDialog } from "./VaultDialog";

export function CheckingDialog({
  open,
  onOpenChange,
  previewUrl,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  previewUrl: string | null;
}) {
  // The bar eases toward 90 percent while the photos are read.
  const [grown, setGrown] = useState(false);
  useEffect(() => {
    if (!open) return;
    const id = window.setTimeout(() => setGrown(true), 30);
    return () => {
      window.clearTimeout(id);
      setGrown(false);
    };
  }, [open]);

  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title="Checking Your Photos"
      size="lg"
      testId="checking-dialog"
    >
      <div
        role="status"
        aria-live="polite"
        data-testid="capture-processing"
        className="flex items-center gap-4 p-6"
      >
        <div className="size-[68px] shrink-0 overflow-hidden rounded-card bg-border/40">
          {previewUrl ? (
            // eslint-disable-next-line @next/next/no-img-element -- local object URL preview
            <img src={previewUrl} alt="" className="size-full object-cover" />
          ) : null}
        </div>
        <div className="flex min-w-0 flex-1 flex-col gap-1">
          <span className="text-body font-semibold text-text">
            Checking your photos
          </span>
          <span className="text-caption text-text-2">
            Checking it follows our rules
          </span>
          <div
            aria-hidden
            className="mt-1 h-1 w-full overflow-hidden rounded-pill bg-border"
          >
            <div
              className="h-full rounded-pill bg-accent-start transition-[width] duration-[1800ms] ease-out motion-reduce:transition-none"
              style={{ width: grown ? "90%" : "8%" }}
            />
          </div>
        </div>
      </div>
    </VaultDialog>
  );
}

export function UploadErrorDialog({
  open,
  onOpenChange,
  onRetry,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onRetry: () => void;
}) {
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title="Upload Two Photos"
      size="lg"
      testId="upload-error-dialog"
    >
      <div
        role="alert"
        className="flex flex-col items-center gap-2 px-10 py-10 text-center"
      >
        <span
          aria-hidden
          className="mb-2 grid size-[60px] place-items-center rounded-pill bg-border/30 text-error"
        >
          <CircleAlert size={28} />
        </span>
        <h3 className="text-body-lg font-semibold text-text">
          Couldn’t upload your photos
        </h3>
        <p className="max-w-[260px] text-body text-text-2">
          Check your connection and try again. Your photos stay on this device
          until they upload.
        </p>
        <DialogAction kind="primary" onClick={onRetry} className="mt-3">
          Try Again
        </DialogAction>
      </div>
    </VaultDialog>
  );
}
