"use client";

// Become a Designer (B8, C13): brand name, location and link, the terms, then
// Submit Application enables the designer profile. Submitted, Error and
// Loading are states of the same pane.
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { AlertCircle, Check } from "lucide-react";
import { useAuth } from "@/auth/AuthContext";
import { useDesignerApplication } from "@/controllers/use-designer-application";
import { payoutsAvailable } from "@/models";
import { Button } from "@/components/ui/Button";
import {
  LineField,
  lineInputClass,
  ListSkeleton,
  PANE_FORM,
  PaneHeader,
} from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";
import { useT } from "@/i18n/I18nProvider";

function Sent({
  title,
  line,
  onBack,
}: {
  title: string;
  line: string;
  onBack: () => void;
}) {
  const t = useT();
  return (
    <div
      role="status"
      className="flex flex-1 flex-col items-center justify-center gap-2 px-6 py-16 text-center"
    >
      <span className="mb-2 grid size-16 place-items-center rounded-pill bg-accent-start/12 text-accent-start">
        <Check size={28} strokeWidth={1.5} aria-hidden />
      </span>
      <p className="font-display text-body-lg font-semibold text-text">
        {title}
      </p>
      <p className="max-w-64 text-body text-text-2">{line}</p>
      <div className="pt-2">
        <Button kind="secondary" onClick={onBack}>
          {t("Back to Settings")}
        </Button>
      </div>
    </div>
  );
}

export function BecomeDesignerPane() {
  const t = useT();
  const { account, refreshAccount } = useAuth();
  const router = useRouter();
  const application = useDesignerApplication(refreshAccount);
  const [brandName, setBrandName] = useState("");
  const [location, setLocation] = useState("");
  const [link, setLink] = useState("");
  const [agreed, setAgreed] = useState(false);
  const back = () => router.push(SETTINGS_HOME);
  const alreadyDesigner = account?.designer.enabled ?? false;
  const submitting = application.phase === "submitting";
  const canSubmit = brandName.trim().length > 0 && agreed && !submitting;

  return (
    <section
      aria-label={t("Become a Designer")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="designer-pane"
    >
      <PaneHeader title={t("Become a Designer")} onBack={back} hideBackOnWide />
      {application.phase === "submitted" ? (
        <Sent
          title={t("Application sent")}
          line={t("We will email you in 2 business days with a decision.")}
          onBack={back}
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
            "flex flex-1 flex-col gap-3 px-4 pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (!canSubmit) return;
            void application.submit({ brandName, location, link });
          }}
        >
          <p className="text-body-lg text-text-2">
            {t(
              "Tell us about your brand. We review applications in 2 business days.",
            )}
          </p>
          {application.phase === "error" ? (
            <div
              role="alert"
              data-testid="application-error"
              className="flex items-start gap-3 border-b border-border py-3"
            >
              <AlertCircle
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
              <LineField
                label={t("Brand Name")}
                error={application.fieldError ?? undefined}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    value={brandName}
                    disabled={submitting}
                    maxLength={60}
                    autoComplete="organization"
                    onChange={(e) => setBrandName(e.target.value)}
                    className={lineInputClass(Boolean(application.fieldError))}
                  />
                )}
              </LineField>
              <LineField label={t("Location")}>
                {({ id }) => (
                  <input
                    id={id}
                    value={location}
                    disabled={submitting}
                    maxLength={80}
                    onChange={(e) => setLocation(e.target.value)}
                    className={lineInputClass()}
                  />
                )}
              </LineField>
              <LineField
                label={t("Instagram or Website")}
                helper={t("Customers see this on your profile.")}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    value={link}
                    disabled={submitting}
                    maxLength={120}
                    onChange={(e) => setLink(e.target.value)}
                    className={lineInputClass()}
                  />
                )}
              </LineField>
              <div className="mt-2 flex items-center gap-3 border-y border-border px-3 py-4">
                <Pressable
                  type="button"
                  role="checkbox"
                  aria-checked={agreed}
                  aria-label={t("I agree to the Designer terms")}
                  disabled={submitting}
                  onClick={() => setAgreed((v) => !v)}
                  className={clsx(
                    "grid size-5 shrink-0 cursor-pointer place-items-center rounded-[6px] border transition-colors duration-120 ease-standard motion-reduce:transition-none",
                    agreed
                      ? "border-accent-start bg-accent-start text-on-accent"
                      : "border-text-2/50 bg-transparent",
                  )}
                >
                  {agreed ? (
                    <Check size={14} strokeWidth={3} aria-hidden />
                  ) : null}
                </Pressable>
                <span className="text-body-lg text-text">
                  {t("I agree to the Designer terms")}
                </span>
              </div>
            </>
          )}
          {/* Under 744 the submit rests at the pane foot; from 744 it sits
              12 px under the form, as Payout Account's Continue does. */}
          <div className="mt-auto pt-6 md:mt-0 md:pt-0">
            <Button
              type="submit"
              kind={canSubmit || submitting ? "primary" : "secondary"}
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
