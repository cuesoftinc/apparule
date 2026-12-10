"use client";

// Add or edit a client (R21): name, contact, notes and the measurement set
// their numbers are taken against.
import { useState } from "react";
import { Banner } from "@/components/ui/Banner";
import { FormRow } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import type { ClientInput } from "@/models/entities/client-book";
import type { MeasurementTemplate } from "@/models/entities/measurement";
import { Pill } from "@/components/dashboard/vault/MeasurementsPanel";
import { DialogAction } from "@/components/dashboard/vault/DialogAction";
import { VaultDialog } from "@/components/dashboard/vault/VaultDialog";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

export function ClientFormDialog({
  open,
  onOpenChange,
  initial,
  title,
  actionLabel,
  onSave,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  initial?: Partial<ClientInput>;
  title: string;
  actionLabel: string;
  onSave: (input: ClientInput) => Promise<void>;
}) {
  const t = useT();
  const [name, setName] = useState(initial?.name ?? "");
  const [contact, setContact] = useState(initial?.contact ?? "");
  const [notes, setNotes] = useState(initial?.notes ?? "");
  const [template, setTemplate] = useState<MeasurementTemplate>(
    initial?.template ?? "women",
  );
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [attempted, setAttempted] = useState(false);
  const nameMissing = name.trim() === "";
  const nameError =
    attempted && nameMissing ? tNow("Add the client’s name") : undefined;

  const save = async () => {
    setAttempted(true);
    if (nameMissing || busy) return;
    setBusy(true);
    setError(null);
    try {
      await onSave({
        name: name.trim(),
        contact: contact.trim(),
        notes,
        template,
      });
      onOpenChange(false);
    } catch {
      setError("Couldn’t save the client — try again.");
    } finally {
      setBusy(false);
    }
  };

  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title={title}
      size="sm"
      testId="client-form-dialog"
    >
      <form
        className="flex flex-col"
        onSubmit={(e) => {
          e.preventDefault();
          void save();
        }}
      >
        <div className="flex max-h-[min(560px,calc(100dvh-220px))] flex-col gap-4 overflow-y-auto px-4 py-4">
          {error ? <Banner tone="error">{error}</Banner> : null}
          <FormRow label={t("Name")} htmlFor="client-name">
            <Input
              id="client-name"
              value={name}
              maxLength={80}
              autoComplete="off"
              error={nameError}
              onChange={(e) => setName(e.target.value)}
            />
          </FormRow>
          <FormRow label={t("Phone or Email")} htmlFor="client-contact">
            <Input
              id="client-contact"
              value={contact}
              maxLength={80}
              autoComplete="off"
              onChange={(e) => setContact(e.target.value)}
            />
          </FormRow>
          <FormRow label={t("Notes")} htmlFor="client-notes">
            <Input
              kind="textarea"
              id="client-notes"
              value={notes}
              maxLength={2000}
              onChange={(e) => setNotes(e.target.value)}
            />
          </FormRow>
          <div className="flex flex-col gap-2">
            <span className="text-body font-semibold text-text">
              {t("Measurement Set")}
            </span>
            <div
              role="group"
              aria-label={t("Measurement set")}
              className="flex gap-1"
            >
              <Pill
                selected={template === "women"}
                onClick={() => setTemplate("women")}
              >
                {t("Women")}
              </Pill>
              <Pill
                selected={template === "men"}
                onClick={() => setTemplate("men")}
              >
                {t("Men")}
              </Pill>
            </div>
          </div>
        </div>
        <div className="grid grid-cols-2 gap-4 border-t border-border p-4">
          <DialogAction kind="secondary" onClick={() => onOpenChange(false)}>
            {t("Cancel")}
          </DialogAction>
          <DialogAction
            type="submit"
            kind="primary"
            loading={busy}
            data-testid="client-save"
          >
            {actionLabel}
          </DialogAction>
        </div>
      </form>
    </VaultDialog>
  );
}
