"use client";

// ConfirmDialog — the one confirm card: a title, one line, an optional lead
// (an avatar, a person) and an optional notice above it, then Cancel and the
// action in one row, Cancel first. Delete, unfollow, block, cancel an order
// and every other yes-or-no ask is this; check:ui-standard keeps new ones off
// a hand-built footer.
import { useState, type ReactNode } from "react";
import { Button } from "./Button";
import { ButtonGroup } from "./ButtonGroup";
import { Sheet } from "./Sheet";
import { useT } from "@/i18n/I18nProvider";

export interface ConfirmDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  /** The one line under the title. */
  body?: ReactNode;
  confirmLabel: ReactNode;
  /** Shown in place of the spinner while the action runs ("Blocking…"). */
  busyLabel?: ReactNode;
  cancelLabel?: string;
  destructive?: boolean;
  /** Settles when the action is done; the button shows busy until then. */
  onConfirm: () => Promise<void> | void;
  /** The action is running elsewhere (a caller that owns the request). */
  busy?: boolean;
  /** A person or thing the ask is about, above the line. */
  lead?: ReactNode;
  /** A failure notice, above everything. */
  notice?: ReactNode;
  testId?: string;
  confirmTestId?: string;
}

export function ConfirmDialog({
  open,
  onOpenChange,
  title,
  body,
  confirmLabel,
  busyLabel,
  cancelLabel,
  destructive = false,
  onConfirm,
  busy: busyOutside,
  lead,
  notice,
  testId,
  confirmTestId,
}: ConfirmDialogProps) {
  const t = useT();
  const [running, setRunning] = useState(false);
  const busy = busyOutside ?? running;
  return (
    <Sheet
      open={open}
      onOpenChange={onOpenChange}
      title={title}
      centered
      size="narrow"
      testId={testId}
    >
      <div className="flex flex-col gap-4">
        {notice}
        {lead}
        {body ? <p className="text-body text-text-2">{body}</p> : null}
        <ButtonGroup fill>
          <Button
            kind="secondary"
            disabled={busy}
            onClick={() => onOpenChange(false)}
          >
            {cancelLabel ?? t("Cancel")}
          </Button>
          <Button
            kind={destructive ? "destructive" : "primary"}
            loading={busy && !busyLabel}
            disabled={busy}
            data-testid={confirmTestId}
            onClick={() => {
              setRunning(true);
              void Promise.resolve(onConfirm()).finally(() =>
                setRunning(false),
              );
            }}
          >
            {busy && busyLabel ? busyLabel : confirmLabel}
          </Button>
        </ButtonGroup>
      </div>
    </Sheet>
  );
}
