"use client";

// Ask an Apparule account to share its measurements (R5). The client sees
// the request in Settings and decides; nothing is read until they agree.
import { useState } from "react";
import { Banner } from "@/components/ui/Banner";
import { FormRow } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import { ApiError } from "@/lib/api";
import { DialogAction } from "@/components/dashboard/vault/DialogAction";
import { VaultDialog } from "@/components/dashboard/vault/VaultDialog";
import { useT } from "@/i18n/I18nProvider";

export function ShareRequestDialog({
  open,
  onOpenChange,
  clientName,
  onAsk,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  clientName: string;
  onAsk: (username: string) => Promise<void>;
}) {
  const t = useT();
  const [username, setUsername] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const ready = username.trim().replace(/^@/, "") !== "";

  const ask = async () => {
    if (!ready || busy) return;
    setBusy(true);
    setError(null);
    try {
      await onAsk(username.trim().replace(/^@/, ""));
      onOpenChange(false);
    } catch (e) {
      setError(
        e instanceof ApiError && e.status === 409
          ? e.message
          : e instanceof ApiError && e.status === 422
            ? "No Apparule account has that username."
            : "Couldn’t send the request — try again.",
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title={t("Ask to Share Measurements")}
      size="sm"
      testId="share-request-dialog"
    >
      <form
        className="flex flex-col gap-4 p-4"
        onSubmit={(e) => {
          e.preventDefault();
          void ask();
        }}
      >
        {error ? <Banner tone="error">{error}</Banner> : null}
        <p className="text-body text-text-2">
          {clientName}{" "}
          {t(
            "sees your request in their Apparule settings and chooses whether to share. Once they agree, their newest measurements show here and update when they measure again. They can stop at any time.",
          )}
        </p>
        <FormRow label={t("Their Apparule Username")} htmlFor="share-username">
          <Input
            id="share-username"
            value={username}
            autoComplete="off"
            autoCapitalize="none"
            placeholder={t("@username")}
            onChange={(e) => setUsername(e.target.value)}
          />
        </FormRow>
        <div className="grid grid-cols-2 gap-4">
          <DialogAction kind="secondary" onClick={() => onOpenChange(false)}>
            {t("Cancel")}
          </DialogAction>
          <DialogAction
            type="submit"
            kind="primary"
            disabled={!ready}
            loading={busy}
            data-testid="share-ask"
          >
            {t("Send Request")}
          </DialogAction>
        </div>
      </form>
    </VaultDialog>
  );
}
