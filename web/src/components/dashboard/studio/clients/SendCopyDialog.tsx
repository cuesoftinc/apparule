"use client";

// Send a client their copy (R21): their newest measurements by email or text,
// to the contact on their entry, with a link that opens without an account.
// The designer confirms the client agreed to receive it.
import clsx from "clsx";
import { useState } from "react";
import { Check } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Pressable } from "@/components/ui/Pressable";
import { VaultDialog } from "@/components/dashboard/vault/VaultDialog";
import { ApiError } from "@/lib/api";
import { useT } from "@/i18n/I18nProvider";

/** Whether a contact is an email address, which the API sends to, or a phone number with its country code. */
export function contactKind(contact: string): "email" | "phone" | null {
  const text = contact.trim();
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(text)) return "email";
  if (/^\+[\d\s().-]{8,18}$/.test(text)) return "phone";
  return null;
}

export function SendCopyDialog({
  open,
  onOpenChange,
  clientName,
  contact,
  onSend,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  clientName: string;
  contact: string;
  onSend: () => Promise<void>;
}) {
  const t = useT();
  const kind = contactKind(contact);
  const [agreed, setAgreed] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const send = async () => {
    if (!agreed || busy || !kind) return;
    setBusy(true);
    setError(null);
    try {
      await onSend();
      onOpenChange(false);
    } catch (e) {
      setError(
        e instanceof ApiError &&
          (e.status === 409 || e.status === 422 || e.status === 429)
          ? e.message
          : t("Couldn’t send the copy — try again."),
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title={t("Send Their Copy")}
      size="sm"
      testId="send-copy-dialog"
    >
      <form
        className="flex flex-col gap-4 p-4"
        onSubmit={(e) => {
          e.preventDefault();
          void send();
        }}
      >
        {error ? <Banner tone="error">{error}</Banner> : null}
        {kind ? (
          <p className="text-body text-text-2">
            {kind === "email"
              ? t(
                  "We email {name} their newest measurements at {contact}, with a link that opens without an account for 14 days.",
                  { name: clientName, contact: contact.trim() },
                )
              : t(
                  "We text {name} a link to their newest measurements at {contact}. It opens without an account for 14 days.",
                  { name: clientName, contact: contact.trim() },
                )}
          </p>
        ) : (
          <Banner tone="error">
            {t(
              "Edit this client to save an email address or a phone number with its country code first.",
            )}
          </Banner>
        )}
        <div className="flex items-center gap-3 border-y border-border px-1 py-4">
          <Pressable
            type="button"
            role="checkbox"
            aria-checked={agreed}
            aria-label={t("{name} agreed to receive their measurements here", {
              name: clientName,
            })}
            disabled={busy || !kind}
            onClick={() => setAgreed((v) => !v)}
            className={clsx(
              "grid size-5 shrink-0 cursor-pointer place-items-center rounded-md border transition-colors duration-120 ease-standard motion-reduce:transition-none",
              agreed
                ? "border-accent-start bg-accent-start text-on-accent"
                : "border-text-2/50 bg-transparent",
            )}
            data-testid="send-copy-consent"
          >
            {agreed ? <Check size={14} aria-hidden /> : null}
          </Pressable>
          <span className="text-body text-text">
            {t("{name} agreed to receive their measurements here", {
              name: clientName,
            })}
          </span>
        </div>
        <div className="grid grid-cols-2 gap-4">
          <Button kind="secondary" onClick={() => onOpenChange(false)}>
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            disabled={!agreed || !kind}
            loading={busy}
            data-testid="send-copy-send"
          >
            {t("Send")}
          </Button>
        </div>
      </form>
    </VaultDialog>
  );
}
