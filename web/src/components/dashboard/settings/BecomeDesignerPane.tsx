"use client";

// Become a Designer (B8, C13): brand name, location and link, the terms, then
// Submit Application enables the designer profile. Submitted, Error and
// Loading are states of the same pane.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Field } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { CircleAlert, Check } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { useDesignerApplication } from "@/controllers/use-designer-application";
import { designerAgeBlocked, payoutsAvailable } from "@/models";
import { TERMS_URL } from "@/lib/support";
import { parseLocation } from "@/lib/parse-location";
import { useCountries } from "@/controllers/use-countries";
import { Button } from "@/components/ui/Button";
import { ListSkeleton, PANE_FORM } from "./PaneParts";
import { DesignerAgeBlocked } from "./DesignerAgeBlocked";
import { SETTINGS_HOME } from "./settings-nav";
import { useT } from "@/i18n/I18nProvider";

function Sent({
  title,
  line,
  onBack,
  actions,
}: {
  title: string;
  line: string;
  onBack: () => void;
  /** Next steps shown in place of Back to Settings. */
  actions?: {
    label: string;
    onClick: () => void;
    kind: "primary" | "secondary";
  }[];
}) {
  const t = useT();
  return (
    <div
      role="status"
      className="flex flex-1 flex-col items-center justify-center gap-2 px-6 py-16 text-center"
    >
      <span className="mb-2 grid size-16 place-items-center rounded-pill bg-accent-start/12 text-accent-start">
        <Check size={28} aria-hidden />
      </span>
      <p className="font-display text-body-lg font-semibold text-text">
        {title}
      </p>
      <p className="max-w-64 text-body text-text-2">{line}</p>
      <div className="flex flex-col gap-2 pt-2">
        {actions ? (
          actions.map((action) => (
            <Button
              key={action.label}
              kind={action.kind}
              onClick={action.onClick}
            >
              {action.label}
            </Button>
          ))
        ) : (
          <Button kind="secondary" onClick={onBack}>
            {t("Back to Settings")}
          </Button>
        )}
      </div>
    </div>
  );
}

export function BecomeDesignerPane() {
  const t = useT();
  const { account, refreshAccount } = useAuth();
  const router = useRouter();
  const application = useDesignerApplication(refreshAccount);
  const countries = useCountries();
  const agreeId = useId();
  const [brandName, setBrandName] = useState("");
  const [location, setLocation] = useState("");
  const [link, setLink] = useState("");
  const [agreed, setAgreed] = useState(false);
  const back = () => router.push(SETTINGS_HOME);
  const alreadyDesigner = account?.designer.enabled ?? false;
  const submitting = application.phase === "submitting";
  const canSubmit = brandName.trim().length > 0 && agreed && !submitting;

  const title = alreadyDesigner
    ? t("Designer Profile")
    : t("Become a Designer");

  return (
    <section
      aria-label={title}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="designer-pane"
    >
      <PageHeader
        title={title}
        back={{ onBack: back, hideFrom: "split" }}
        headingLevel={2}
      />
      {designerAgeBlocked(account) && !alreadyDesigner ? (
        <DesignerAgeBlocked />
      ) : application.phase === "submitted" ? (
        <Sent
          title={t("Welcome, designer")}
          line={t(
            "Your designer profile is active. Add a payout account to accept requests, then post your first look.",
          )}
          onBack={back}
          actions={[
            {
              label: t("Add Payout Account"),
              onClick: () => router.push("/dashboard/settings/payout"),
              kind: "primary",
            },
            {
              label: t("Post a Look"),
              onClick: () => router.push("/dashboard/create"),
              kind: "secondary",
            },
          ]}
        />
      ) : alreadyDesigner ? (
        <Sent
          title={t("Designer profile active")}
          line={
            payoutsAvailable(account)
              ? t(
                  "Your designer profile is active. Add a payout account to accept requests.",
                )
              : t(
                  "Payouts aren't available on this account, so its looks don't take requests.",
                )
          }
          onBack={back}
        />
      ) : (
        <form
          className={clsx(
            "flex flex-1 flex-col gap-3 px-page pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (!canSubmit) return;
            void application.submit({
              brandName,
              location,
              link,
              profileLocation: account?.profile_location?.country
                ? null
                : parseLocation(location, countries),
            });
          }}
        >
          <p className="text-body-lg text-text-2">
            {t(
              "Tell us about your brand. Your designer profile is active as soon as you submit.",
            )}
          </p>
          {application.phase === "error" ? (
            <div
              role="alert"
              data-testid="application-error"
              className="flex items-start gap-3 border-b border-border py-3"
            >
              <CircleAlert
                size={20}
                aria-hidden
                className="mt-0.5 shrink-0 text-error"
              />
              <span className="flex flex-col">
                <span className="text-body-lg text-text">
                  {t("Couldn't send your application")}
                </span>
                <span className="text-caption text-text-2">
                  {t("Check your connection and try again.")}
                </span>
              </span>
            </div>
          ) : null}
          {submitting ? (
            <ListSkeleton />
          ) : (
            <>
              <Field
                label={t("Brand Name")}
                error={application.fieldError ?? undefined}
              >
                {({ id, describedBy }) => (
                  <Input
                    invalid={Boolean(application.fieldError)}
                    id={id}
                    aria-describedby={describedBy}
                    value={brandName}
                    disabled={submitting}
                    maxLength={60}
                    autoComplete="organization"
                    onChange={(e) => setBrandName(e.target.value)}
                  />
                )}
              </Field>
              <Field label={t("Location")}>
                {({ id }) => (
                  <Input
                    id={id}
                    value={location}
                    disabled={submitting}
                    maxLength={80}
                    onChange={(e) => setLocation(e.target.value)}
                  />
                )}
              </Field>
              <Field
                label={t("Instagram or Website")}
                helper={t("Customers see this on your profile.")}
              >
                {({ id, describedBy }) => (
                  <Input
                    id={id}
                    aria-describedby={describedBy}
                    value={link}
                    disabled={submitting}
                    maxLength={120}
                    onChange={(e) => setLink(e.target.value)}
                  />
                )}
              </Field>
              <div className="mt-2 flex flex-col gap-1 border-y border-border px-3 py-4">
                <div className="flex items-center gap-3">
                  <Pressable
                    type="button"
                    id={agreeId}
                    role="checkbox"
                    aria-checked={agreed}
                    disabled={submitting}
                    onClick={() => setAgreed((v) => !v)}
                    className={clsx(
                      "grid size-5 shrink-0 cursor-pointer place-items-center rounded-md border transition-colors duration-120 ease-standard motion-reduce:transition-none",
                      agreed
                        ? "border-accent-start bg-accent-start text-on-accent"
                        : "border-text-2/50 bg-transparent",
                    )}
                  >
                    {agreed ? <Check size={14} aria-hidden /> : null}
                  </Pressable>
                  <label
                    htmlFor={agreeId}
                    className="cursor-pointer text-body-lg text-text"
                  >
                    {t("I agree to the Designer terms")}
                  </label>
                </div>
                <a
                  href={TERMS_URL}
                  target="_blank"
                  rel="noreferrer"
                  className="cursor-pointer self-start pl-8 text-caption font-semibold text-link hover:underline"
                >
                  {t("Read the Designer terms")}
                </a>
              </div>
            </>
          )}
          {/* Under 744 the submit rests at the pane foot; from 744 it sits
              12 px under the form, as Payout Account's Continue does. */}
          <div className="mt-auto pt-6 md:mt-0 md:pt-0">
            <Button
              type="submit"
              kind="primary"
              disabled={!canSubmit}
              loading={submitting}
              className="w-full"
            >
              {application.phase === "error"
                ? t("Try Again")
                : t("Submit Application")}
            </Button>
          </div>
        </form>
      )}
    </section>
  );
}
