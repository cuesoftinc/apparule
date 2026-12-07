"use client";

// Settings · Parent Approval for a 13 to 17 account: where the approval
// stands, where the newest link went, and a new link to the same or another
// parent or guardian until one approves.
import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { Mail } from "lucide-react";
import { useAuth } from "@/auth/AuthContext";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import {
  PARENT_APPROVAL,
  parentConsentBanner,
  waitingForParent,
} from "@/components/parent-consent/parent-consent-copy";
import { useParentConsentResend } from "@/controllers/use-parent-consent";
import { useToasts } from "../toast-context";
import { ListSkeleton, PaneError, PaneHeader } from "./PaneParts";
import { SectionHead, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";

const EMAIL_SHAPE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function shortDate(iso: string) {
  return new Intl.DateTimeFormat(undefined, { dateStyle: "medium" }).format(
    new Date(iso),
  );
}

export function ParentApprovalPane() {
  const settings = useSettingsData();
  const { refreshAccount } = useAuth();
  const router = useRouter();
  const { showToast } = useToasts();
  const { account } = settings;
  const consent = account?.parent_consent ?? null;
  const [email, setEmail] = useState<string | null>(null);
  const [formatError, setFormatError] = useState<string | null>(null);
  const resend = useParentConsentResend(() => {
    void settings.reload();
    void refreshAccount();
  });
  const fieldId = useId();
  const value = email ?? consent?.parent_email ?? "";

  const send = async () => {
    const address = value.trim();
    if (address.length > 254 || !EMAIL_SHAPE.test(address)) {
      setFormatError("Enter a valid email address.");
      return;
    }
    setFormatError(null);
    if (await resend.send(address)) {
      showToast({ kind: "success", message: `Link sent to ${address}` });
    }
  };

  return (
    <section
      aria-label={PARENT_APPROVAL}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="parent-approval-pane"
    >
      <PaneHeader
        title={PARENT_APPROVAL}
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {settings.loading ? (
        <ListSkeleton />
      ) : settings.error || !account ? (
        <PaneError
          title="Couldn't load your account"
          onRetry={() => void settings.reload()}
        />
      ) : !consent ? (
        <div className="px-4 py-2">
          <Banner tone="info">
            Your account does not need a parent or guardian&apos;s approval.
          </Banner>
        </div>
      ) : (
        <div className="flex flex-col">
          <div className="px-4 pb-2">
            <Banner tone={parentConsentBanner(consent).tone}>
              {parentConsentBanner(consent).message}
            </Banner>
          </div>
          {consent.parent_email && consent.sent_at ? (
            <SettingsRow
              icon={Mail}
              title="Sent To"
              subtitle={consent.parent_email}
              value={
                waitingForParent(consent) &&
                !consent.expired &&
                consent.expires_at
                  ? `Expires ${shortDate(consent.expires_at)}`
                  : `Sent ${shortDate(consent.sent_at)}`
              }
              chevron={false}
            />
          ) : null}
          {waitingForParent(consent) ? (
            <>
              <SectionHead>Send a New Link</SectionHead>
              <form
                noValidate
                className="flex flex-col gap-3 px-4 pb-6 pt-1"
                onSubmit={(event) => {
                  event.preventDefault();
                  void send();
                }}
              >
                <div className="flex flex-col gap-2">
                  <label
                    htmlFor={fieldId}
                    className="text-body font-semibold text-text"
                  >
                    Parent or Guardian Email
                  </label>
                  <Input
                    id={fieldId}
                    type="email"
                    inputMode="email"
                    autoComplete="email"
                    placeholder="parent@example.com"
                    value={value}
                    error={formatError ?? resend.error ?? undefined}
                    onChange={(event) => {
                      setEmail(event.target.value);
                      setFormatError(null);
                      resend.clearError();
                    }}
                  />
                  {formatError || resend.error ? null : (
                    <p className="text-caption text-text-2">
                      A new link replaces the one sent before.
                    </p>
                  )}
                </div>
                <Button
                  type="submit"
                  loading={resend.busy}
                  className="w-full min-[880px]:w-auto min-[880px]:self-start"
                  data-testid="parent-consent-resend"
                >
                  Send New Link
                </Button>
              </form>
            </>
          ) : null}
        </div>
      )}
    </section>
  );
}
