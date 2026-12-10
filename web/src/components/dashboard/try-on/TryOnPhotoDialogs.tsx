"use client";

// The two questions the Photo tab asks: may the shopper's own photo go to the
// try-on provider (once), and delete their pictures of this look.
import { useState } from "react";
import { DialogAction } from "@/components/dashboard/vault/DialogAction";
import { VaultDialog } from "@/components/dashboard/vault/VaultDialog";
import { tNow, N_ } from "@/i18n/marker";

export const CONSENT_COPY = N_(
  "Your photo is sent to our try-on provider to make this picture. Only you can see it, and you can delete it any time.",
);

/** The Measure tab's portrait is made from the same photo, so its question says so. */
export const PORTRAIT_CONSENT_COPY = N_(
  "Your photo is sent to our try-on provider to make this portrait. It is also used for your pictures in Try On. Only you can see it, and you can delete it any time.",
);

export function TryOnConsentDialog({
  open,
  onAllow,
  onNotNow,
  onClose,
  title = N_("Use Your Photo for Try On"),
  body = CONSENT_COPY,
}: {
  title?: string;
  body?: string;
  open: boolean;
  onAllow: () => Promise<void>;
  onNotNow: () => Promise<void>;
  /** Closed with the close control: the question stays, asked again from the picture's box. */
  onClose: () => void;
}) {
  const [busy, setBusy] = useState<"allow" | "not_now" | null>(null);
  const run = async (which: "allow" | "not_now", fn: () => Promise<void>) => {
    setBusy(which);
    try {
      await fn();
    } finally {
      setBusy(null);
    }
  };
  return (
    <VaultDialog
      open={open}
      onOpenChange={(next) => {
        if (!next) onClose();
      }}
      title={title}
      size="sm"
      testId="try-on-consent"
    >
      <div className="flex flex-col gap-5 p-6">
        <p className="text-body text-text">{body}</p>
        <div className="flex flex-col gap-3 sm:flex-row-reverse">
          <DialogAction
            className="flex-1"
            loading={busy === "allow"}
            disabled={busy !== null}
            onClick={() => void run("allow", onAllow)}
          >
            {tNow("Allow")}
          </DialogAction>
          <DialogAction
            kind="secondary"
            className="flex-1"
            loading={busy === "not_now"}
            disabled={busy !== null}
            onClick={() => void run("not_now", onNotNow)}
          >
            {tNow("Not Now")}
          </DialogAction>
        </div>
      </div>
    </VaultDialog>
  );
}

export const DELETE_COPY = N_(
  "Your pictures of this look are removed from our servers. You can make a new one any time.",
);

export function TryOnDeleteDialog({
  open,
  onOpenChange,
  onConfirm,
  body = DELETE_COPY,
}: {
  body?: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onConfirm: () => Promise<void>;
}) {
  const [busy, setBusy] = useState(false);
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title={tNow("Delete This Picture")}
      size="sm"
      testId="try-on-delete"
    >
      <div className="flex flex-col gap-5 p-6">
        <p className="text-body text-text">{body}</p>
        <div className="flex flex-col gap-3 sm:flex-row-reverse">
          <DialogAction
            kind="danger"
            className="flex-1"
            loading={busy}
            onClick={async () => {
              setBusy(true);
              try {
                await onConfirm();
              } finally {
                setBusy(false);
                onOpenChange(false);
              }
            }}
          >
            {tNow("Delete")}
          </DialogAction>
          <DialogAction
            kind="secondary"
            className="flex-1"
            disabled={busy}
            onClick={() => onOpenChange(false)}
          >
            {tNow("Cancel")}
          </DialogAction>
        </div>
      </div>
    </VaultDialog>
  );
}
