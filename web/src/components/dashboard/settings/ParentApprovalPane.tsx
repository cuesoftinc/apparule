"use client";

// Parent Approval for a 13 to 17 account: where the approval stands, where
// the newest link went, and a new link until a parent or guardian approves.
// Once a parent declined, a new link goes only to that parent. The Settings
// pane, and the whole screen of a held account (ParentHold).
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import {
  ArrowLeft,
  FileText,
  Lock,
  Mail,
  Trash2,
  User,
} from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import {
  DECLINED_ONLY,
  PARENT_APPROVAL,
  consentDate,
  parentConsentBanner,
  waitingForParent,
} from "@/components/parent-consent/parent-consent-copy";
import {
  useParentConsentNotices,
  useParentConsentResend,
  parentNameProblem,
} from "@/controllers/use-parent-consent";
import { NotificationRow } from "@/components/ui/NotificationRow";
import { PRIVACY_NOTICE_URL, TERMS_URL } from "@/lib/support";
import type { Account } from "@/models";
import { useToasts } from "../toast-context";
import { ListSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { HELP_ICON, SETTINGS_HOME, SUPPORT_HREF } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

const EMAIL_SHAPE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

export function ParentApprovalPane() {
  const settings = useSettingsData();
  const { refreshAccount } = useAuth();
  const router = useRouter();
  return (
    <ParentApprovalView
      account={settings.account}
      loading={settings.loading}
      failed={Boolean(settings.error)}
      reload={() => {
        void settings.reload();
        void refreshAccount();
      }}
      onBack={() => router.push(SETTINGS_HOME)}
    />
  );
}

export function ParentApprovalView({
  account,
  loading,
  failed,
  reload,
  onBack,
  held = false,
  onDelete,
}: {
  account: Account | null;
  loading: boolean;
  failed: boolean;
  reload: () => void;
  /** Settings only: a held account has nowhere to go back to. */
  onBack?: () => void;
  /** The only screen of an account no parent has approved yet. */
  held?: boolean;
  onDelete?: () => void;
}) {
  const t = useT();
  const auth = useAuth();
  const router = useRouter();
  const { showToast } = useToasts();
  const consent = account?.parent_consent ?? null;
  const [email, setEmail] = useState<string | null>(null);
  const [name, setName] = useState<string | null>(null);
  const [formatError, setFormatError] = useState<string | null>(null);
  const [nameFormatError, setNameFormatError] = useState<string | null>(null);
  const resend = useParentConsentResend(reload);
  const { notices } = useParentConsentNotices(reload);
  const fieldId = useId();
  const nameFieldId = useId();
  const declinedBy = consent?.declined_by ?? null;
  const value = declinedBy ?? email ?? consent?.parent_email ?? "";
  const nameValue = name ?? consent?.parent_name ?? "";

  const send = async () => {
    const address = value.trim();
    const nameProblem = parentNameProblem(nameValue);
    const emailBad = address.length > 254 || !EMAIL_SHAPE.test(address);
    setNameFormatError(nameProblem ? tNow(nameProblem) : null);
    setFormatError(emailBad ? tNow("Enter a valid email address.") : null);
    if (nameProblem || emailBad) return;
    if (await resend.send({ name: nameValue.trim(), email: address })) {
      showToast({
        kind: "success",
        message: tNow("Link sent to {email}", { email: address }),
      });
    }
  };

  return (
    <section
      aria-label={PARENT_APPROVAL}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="parent-approval-pane"
    >
      <PageHeader
        title={PARENT_APPROVAL}
        back={{ onBack, hideFrom: held ? undefined : "split" }}
        headingLevel={held ? 1 : 2}
      />
      {loading ? (
        <ListSkeleton />
      ) : failed || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load your account")}
          onRetry={reload}
        />
      ) : !consent ? (
        <div className="px-page py-2">
          <Banner tone="info">
            {t("Your account does not need a parent or guardian's approval.")}
          </Banner>
        </div>
      ) : (
        <div className="flex flex-col">
          <div className="px-page pb-2">
            <Banner tone={parentConsentBanner(consent).tone}>
              {parentConsentBanner(consent).message}
            </Banner>
          </div>
          {consent.parent_name ? (
            <SettingsRow
              icon={User}
              title={t("Parent or Guardian")}
              subtitle={consent.parent_name}
              wrapSubtitle
              chevron={false}
              testId="parent-consent-name"
            />
          ) : null}
          {consent.parent_email && consent.sent_at ? (
            <SettingsRow
              icon={Mail}
              title={t("Sent To")}
              subtitle={consent.parent_email}
              wrapSubtitle
              note={
                waitingForParent(consent) &&
                !consent.expired &&
                consent.expires_at
                  ? t("Expires {date}", {
                      date: consentDate(consent.expires_at),
                    })
                  : t("Sent {date}", { date: consentDate(consent.sent_at) })
              }
              chevron={false}
              testId="parent-consent-sent-to"
            />
          ) : null}
          {notices.length > 0 ? (
            <>
              <GroupTitle>{t("Notices")}</GroupTitle>
              <div data-testid="parent-consent-notices">
                {notices.slice(0, 5).map((n) => (
                  <NotificationRow key={n.id} notification={n} />
                ))}
              </div>
            </>
          ) : null}
          {waitingForParent(consent) ? (
            <>
              <GroupTitle>{t("Send a New Link")}</GroupTitle>
              <form
                noValidate
                className="flex flex-col gap-3 px-page pb-6 pt-1"
                onSubmit={(event) => {
                  event.preventDefault();
                  void send();
                }}
              >
                <div className="flex flex-col gap-2">
                  <label
                    htmlFor={nameFieldId}
                    className="text-body font-semibold text-text"
                  >
                    {t("Parent or Guardian Name")}
                  </label>
                  <Input
                    id={nameFieldId}
                    type="text"
                    autoComplete="off"
                    maxLength={80}
                    placeholder={t("Full name")}
                    value={nameValue}
                    error={nameFormatError ?? undefined}
                    onChange={(event) => {
                      setName(event.target.value);
                      setNameFormatError(null);
                      resend.clearError();
                    }}
                  />
                </div>
                <div className="flex flex-col gap-2">
                  <label
                    htmlFor={fieldId}
                    className="text-body font-semibold text-text"
                  >
                    {t("Parent or Guardian Email")}
                  </label>
                  <Input
                    id={fieldId}
                    type="email"
                    inputMode="email"
                    autoComplete="email"
                    placeholder={t("parent@example.com")}
                    value={value}
                    readOnly={declinedBy !== null}
                    error={formatError ?? resend.error ?? undefined}
                    onChange={(event) => {
                      setEmail(event.target.value);
                      setFormatError(null);
                      resend.clearError();
                    }}
                  />
                  {formatError || resend.error ? null : (
                    <p className="text-caption text-text-2">
                      {declinedBy !== null
                        ? DECLINED_ONLY
                        : t("A new link replaces the one sent before.")}
                    </p>
                  )}
                </div>
                <Button
                  type="submit"
                  loading={resend.busy}
                  className="w-full min-[880px]:w-auto min-[880px]:self-start"
                  data-testid="parent-consent-resend"
                >
                  {t("Send New Link")}
                </Button>
              </form>
            </>
          ) : null}
          {held ? (
            <>
              <GroupTitle>{t("Help and Support")}</GroupTitle>
              <SettingsRow
                icon={HELP_ICON}
                title={t("Contact Support")}
                href={SUPPORT_HREF}
                external
                testId="parent-hold-support"
              />
              <SettingsRow
                icon={FileText}
                title={t("Terms of Service")}
                href={TERMS_URL}
                external
              />
              <SettingsRow
                icon={Lock}
                title={t("Privacy Policy")}
                href={PRIVACY_NOTICE_URL}
                external
              />
              <GroupTitle>{t("Account")}</GroupTitle>
              <SettingsRow
                icon={ArrowLeft}
                title={t("Log Out")}
                chevron={false}
                testId="parent-hold-log-out"
                onClick={() => {
                  void auth.signOut().then(() => router.replace("/signin"));
                }}
              />
              <SettingsRow
                icon={Trash2}
                title={t("Delete Account")}
                subtitle={t("Removes your profile after 30 days")}
                danger
                testId="parent-hold-delete"
                onClick={onDelete}
              />
            </>
          ) : null}
        </div>
      )}
    </section>
  );
}
