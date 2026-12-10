"use client";

// Shared by the press and buyer panes: the staff check and a labelled input.
import { useState } from "react";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { useT } from "@/i18n/I18nProvider";
import type { Verification } from "@/models/entities/trade";
import { LineField, lineInputClass } from "./PaneParts";
import { SectionHead } from "./SettingsRow";

const STATUS_KEY = {
  unverified: "verificationUnverified",
  pending: "verificationPending",
  verified: "verificationVerified",
  rejected: "verificationRejected",
} as const;

export function TextLine({
  label,
  value,
  onChange,
  type = "text",
  error,
  maxLength,
  multiline = false,
}: {
  label: string;
  value: string;
  onChange: (next: string) => void;
  type?: string;
  error?: string;
  maxLength?: number;
  multiline?: boolean;
}) {
  return (
    <LineField label={label} error={error}>
      {({ id, describedBy }) =>
        multiline ? (
          <textarea
            id={id}
            aria-describedby={describedBy}
            value={value}
            maxLength={maxLength}
            rows={3}
            onChange={(e) => onChange(e.target.value)}
            className={`${lineInputClass(Boolean(error))} h-auto py-3`}
          />
        ) : (
          <input
            id={id}
            type={type}
            aria-describedby={describedBy}
            value={value}
            maxLength={maxLength}
            onChange={(e) => onChange(e.target.value)}
            className={lineInputClass(Boolean(error))}
          />
        )
      }
    </LineField>
  );
}

/** The status in words, the reason a request was turned down, and the request form. */
export function VerificationBlock({
  verification,
  busy,
  onRequest,
}: {
  verification: Verification;
  busy: boolean;
  onRequest: (url: string, note: string) => Promise<boolean>;
}) {
  const t = useT();
  const [url, setUrl] = useState("");
  const [note, setNote] = useState("");
  const canRequest =
    verification.status === "unverified" || verification.status === "rejected";
  return (
    <section data-testid="verification-block" className="flex flex-col">
      <SectionHead>{t("verificationSection")}</SectionHead>
      <div className="flex flex-col gap-3 px-4 pb-4">
        <p
          className="text-body-lg font-semibold text-text"
          data-testid="verification-status"
        >
          {t(STATUS_KEY[verification.status])}
        </p>
        {verification.status === "rejected" && verification.decision_note ? (
          <Banner tone="warn">{verification.decision_note}</Banner>
        ) : null}
        {canRequest ? (
          <>
            <TextLine
              label={t("verificationEvidenceUrl")}
              value={url}
              type="url"
              onChange={setUrl}
            />
            <TextLine
              label={t("verificationNote")}
              value={note}
              onChange={setNote}
              maxLength={500}
              multiline
            />
            <Button
              kind="tonal"
              loading={busy}
              onClick={() => void onRequest(url.trim(), note.trim())}
            >
              {t("verificationRequest")}
            </Button>
          </>
        ) : null}
      </div>
    </section>
  );
}
