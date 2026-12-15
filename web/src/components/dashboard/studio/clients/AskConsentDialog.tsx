"use client";

// Ask a client with no Apparule account for consent (#404): the contact on
// their entry gets an email or a text with a link that opens without an
// account and lists who asks, what for and the measurements shown here.
import { useState } from "react";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { Sheet } from "@/components/ui/Sheet";
import { ApiError } from "@/lib/api";
import { useT } from "@/i18n/I18nProvider";
import { contactKind } from "./SendCopyDialog";

export function AskConsentDialog({
  open,
  onOpenChange,
  clientName,
  contact,
  measures,
  onSend,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  clientName: string;
  contact: string;
  /** The measure names the customer's page will list. */
  measures: string[];
  onSend: (measures: string[]) => Promise<void>;
}) {
  const t = useT();
  const kind = contactKind(contact);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const send = async () => {
    if (busy || !kind) return;
    setBusy(true);
    setError(null);
    try {
      await onSend(measures);
      onOpenChange(false);
    } catch (e) {
      setError(
        e instanceof ApiError && [409, 422, 429].includes(e.status)
          ? e.message
          : t("Couldn’t send the request — try again."),
      );
    } finally {
      setBusy(false);
    }
  };

  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      title={t("Ask for Consent")}
      size="narrow"
      testId="ask-consent-dialog"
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
                  "We email {name} at {contact} a link that shows what you will keep and why, and lets them agree or decline. It works for 7 days without an account.",
                  { name: clientName, contact: contact.trim() },
                )
              : t(
                  "We text {name} at {contact} a link that shows what you will keep and why, and lets them agree or decline. It works for 7 days without an account.",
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
        <div className="flex flex-col gap-2 border-y border-border py-4">
          <p className="text-caption text-text-2">
            {t("The page will list these measurements:")}
          </p>
          <ul
            data-testid="ask-consent-measures"
            className="flex flex-wrap gap-2"
          >
            {measures.map((name) => (
              <li
                key={name}
                className="rounded-pill border border-border bg-bg px-3 py-1 text-caption text-text"
              >
                {humanizeMeasureName(name)}
              </li>
            ))}
          </ul>
        </div>
        <div className="grid grid-cols-2 gap-4">
          <Button kind="secondary" onClick={() => onOpenChange(false)}>
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            disabled={!kind}
            loading={busy}
            data-testid="ask-consent-send"
          >
            {t("Send")}
          </Button>
        </div>
      </form>
    </Sheet>
  );
}
