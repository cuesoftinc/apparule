"use client";

// Report sheet SF1 as a centred card: the reasons as radio rows, Send Report.
// One dialog for a message, a group and a person.
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { useState } from "react";
import type { ReportReason, ReportSubjectKind } from "@/models";
import { Button } from "@/components/ui/Button";

const REASONS: { value: ReportReason; label: string }[] = [
  { value: "harassment", label: "Harassment" },
  { value: "spam", label: "Spam" },
  { value: "inappropriate", label: "Inappropriate content" },
  { value: "other", label: "Other" },
];

export interface ReportTarget {
  kind: ReportSubjectKind;
  id: string;
  title: string;
}

export function ReportDialog({
  target,
  submitting,
  onSubmit,
  onClose,
}: {
  target: ReportTarget | null;
  submitting: boolean;
  onSubmit: (target: ReportTarget, reason: ReportReason) => void;
  onClose: () => void;
}) {
  const [reason, setReason] = useState<ReportReason | null>(null);
  const close = () => {
    setReason(null);
    onClose();
  };
  return (
    <RadixDialog.Root
      open={target !== null}
      onOpenChange={(o) => !o && close()}
    >
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-30 bg-scrim/40" />
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="report-dialog"
          className="fixed left-1/2 top-1/2 z-40 w-[min(360px,calc(100vw-32px))] -translate-x-1/2 -translate-y-1/2 overflow-hidden rounded-[24px] bg-bg-elev py-2 shadow-lg"
        >
          <RadixDialog.Title className="px-4 pb-2 pt-2 text-center font-display text-body-lg font-bold text-text">
            {target?.title ?? "Report"}
          </RadixDialog.Title>
          <div role="radiogroup" aria-label="Reason" className="flex flex-col">
            {REASONS.map((r) => (
              <button
                key={r.value}
                type="button"
                role="radio"
                aria-checked={reason === r.value}
                onClick={() => setReason(r.value)}
                className="flex h-12 w-full items-center gap-3 px-4 text-left text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
              >
                <span
                  aria-hidden="true"
                  className={clsx(
                    "grid size-5 place-items-center rounded-pill border-2",
                    reason === r.value ? "border-accent" : "border-line-strong",
                  )}
                >
                  {reason === r.value ? (
                    <span className="size-2.5 rounded-pill bg-accent" />
                  ) : null}
                </span>
                {r.label}
              </button>
            ))}
          </div>
          <div className="flex gap-2 px-4 pb-2 pt-3">
            <Button kind="tonal" className="h-11 flex-1" onClick={close}>
              Cancel
            </Button>
            <Button
              className="h-11 flex-1"
              disabled={!reason || !target}
              loading={submitting}
              onClick={() => {
                if (target && reason) {
                  onSubmit(target, reason);
                  setReason(null);
                }
              }}
            >
              Send Report
            </Button>
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
