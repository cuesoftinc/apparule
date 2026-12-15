"use client";

// Payout Account (B8, C13): bank Select and account number with the Paystack
// resolution states (resolving, resolved name, mismatch, failed after 3
// tries), then Confirm Account attaches it. Render-only over usePayoutAccount.
// The banks are the API's for the profile's own country: with no country the
// pane asks for one, and where payouts do not reach yet it says so.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Field } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import { activeLocale } from "@/i18n/active";
import { useCallback, useEffect, useState } from "react";
import clsx from "clsx";
import { useRouter } from "next/navigation";
import { CircleAlert, Check, CreditCard } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { useAuth } from "@/auth/AuthContext";
import { designerAgeBlocked, payoutsAvailable } from "@/models";
import {
  SUPPORT_URL,
  usePayoutAccount,
} from "@/controllers/use-payout-account";
import { Button } from "@/components/ui/Button";
import { Select } from "@/components/ui/Select";
import { useToasts } from "../toast-context";
import type { PayoutBanks } from "@/models";
import { designerRepo } from "@/models/repositories/designer-repo";
import { PaneFormSkeleton, PANE_FORM } from "./PaneParts";
import { EmptyState } from "@/components/ui/EmptyState";
import { ConnectPayouts } from "./ConnectPayouts";
import { DesignerAgeBlocked } from "./DesignerAgeBlocked";
import { SETTINGS_HOME } from "./settings-nav";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

type BanksState =
  | { phase: "loading" }
  | { phase: "failed" }
  | { phase: "ready"; banks: PayoutBanks };

/** The country's English name, from the browser's own region names. */
function countryName(code: string): string {
  try {
    return (
      new Intl.DisplayNames([activeLocale()], { type: "region" }).of(code) ??
      code
    );
  } catch {
    return code;
  }
}

function Unavailable({
  title,
  body,
  action,
}: {
  title: string;
  body: string;
  action?: { label: string; onClick: () => void };
}) {
  return (
    <div
      data-testid="payout-unavailable"
      className="flex flex-1 flex-col items-center justify-center gap-3 px-6 py-16 text-center"
    >
      <p className="text-body-lg font-semibold text-text">{title}</p>
      <p className="text-body text-text-2">{body}</p>
      {action ? (
        <Button kind="primary" onClick={action.onClick}>
          {action.label}
        </Button>
      ) : null}
    </div>
  );
}

export function PayoutAccountPane() {
  const t = useT();
  const { account, refreshAccount } = useAuth();
  const router = useRouter();
  const { showToast } = useToasts();
  const payout = usePayoutAccount();
  const [where, setWhere] = useState<BanksState>({ phase: "loading" });
  const [picked, setPicked] = useState<string | null>(null);
  const [accountNumber, setAccountNumber] = useState("");
  const digits = accountNumber.replace(/\D/g, "").slice(0, 10);
  const { resolution } = payout;
  const unavailable = resolution.phase === "unavailable";
  const busy =
    resolution.phase === "resolving" || payout.attaching || unavailable;
  const designer = account?.designer.enabled ?? false;
  const neverPaid = !payoutsAvailable(account);
  const underAge = designerAgeBlocked(account);
  const banks =
    where.phase === "ready" && where.banks.available ? where.banks.items : [];
  const options = banks.map((b) => ({ value: b.code, label: b.name }));
  const bankCode = picked ?? "";
  const ready = digits.length === 10 && bankCode !== "";

  const fetchBanks = useCallback(
    () =>
      designerRepo.banks().then(
        (banks) => setWhere({ phase: "ready", banks }),
        () => setWhere({ phase: "failed" }),
      ),
    [],
  );
  useEffect(() => {
    if (designer && !neverPaid && !underAge) void fetchBanks();
  }, [designer, neverPaid, underAge, fetchBanks]);
  const retryBanks = () => {
    setWhere({ phase: "loading" });
    void fetchBanks();
  };

  const edit = (next: () => void) => {
    if (resolution.phase !== "idle") payout.reset();
    next();
  };

  const confirm = async () => {
    const attached = await payout.attach();
    if (!attached) return;
    await refreshAccount();
    showToast({ kind: "success", message: N_("Payout account saved") });
    router.push("/dashboard/earnings");
  };

  const failedMessage =
    resolution.phase === "unavailable"
      ? resolution.message
      : resolution.phase === "failed"
        ? payout.exhausted
          ? tNow("We couldn't verify this account after 3 tries.")
          : resolution.message
        : null;

  return (
    <section
      aria-label={t("Payout Account")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="payout-pane"
    >
      <PageHeader
        title={t("Payout Account")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {underAge ? (
        <DesignerAgeBlocked />
      ) : !designer ? (
        <EmptyState
          context="notice"
          role="status"
          icon={CreditCard}
          className="flex-1 justify-center"
          line={t(
            "Payouts are for designer profiles. Become a designer to add a bank account.",
          )}
          ctaLabel={t("Become a Designer")}
          onCta={() => router.push("/dashboard/settings/designer")}
        />
      ) : neverPaid ? (
        <div data-testid="payouts-unavailable" className="px-page pt-2">
          <Banner tone="info">
            {t("Payout details can't be added to this account.")}
          </Banner>
        </div>
      ) : where.phase === "loading" ? (
        <PaneFormSkeleton intro={2} fields={["line", "helper"]} />
      ) : where.phase === "failed" ? (
        <ErrorState
          fill
          title={t("Your banks couldn’t be loaded")}
          onRetry={retryBanks}
        />
      ) : where.banks.route === "stripe" ? (
        <ConnectPayouts country={countryName(where.banks.country)} />
      ) : !where.banks.available && !where.banks.country ? (
        <Unavailable
          title={t("Add your country to set up payouts")}
          body={t("Payouts go to a bank in the country on your profile.")}
          action={{
            label: N_("Edit Location"),
            onClick: () =>
              router.push(
                "/dashboard/settings/location?next=/dashboard/designer/onboarding",
              ),
          }}
        />
      ) : !where.banks.available ? (
        <Unavailable
          title={t("Payouts aren’t available in {country} yet", {
            country: countryName(where.banks.country),
          })}
          body={t("Your looks and requests work as usual.")}
        />
      ) : (
        <form
          className={clsx(
            "flex flex-1 flex-col gap-3 px-page pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (resolution.phase === "resolved") void confirm();
            else if (ready && !busy) {
              void payout.resolve(bankCode, digits);
            }
          }}
        >
          <p className="text-body-lg text-text-2">
            {where.banks.country === "NG"
              ? t(
                  "Payouts go to a Nigerian bank account in your verified name. We check it with Paystack.",
                )
              : t(
                  "Payouts go to a bank account in your verified name. We check it with Paystack.",
                )}
          </p>
          <Field label={t("Bank")}>
            {() => (
              <Select
                aria-label={t("Bank")}
                options={options}
                value={bankCode || undefined}
                placeholder={t("Select your bank")}
                searchable
                searchLabel={t("Search banks")}
                disabled={busy}
                onValueChange={(v) => edit(() => setPicked(v))}
              />
            )}
          </Field>
          <Field
            label={t("Account Number")}
            helper={digits.length === 0 ? t("10 digits") : undefined}
          >
            {({ id, describedBy }) => (
              <Input
                id={id}
                aria-describedby={describedBy}
                inputMode="numeric"
                autoComplete="off"
                value={digits}
                disabled={busy}
                onChange={(e) => edit(() => setAccountNumber(e.target.value))}
              />
            )}
          </Field>

          {resolution.phase === "resolving" ? (
            <div
              role="status"
              aria-busy="true"
              data-testid="resolving"
              className="flex items-center gap-3 border-b border-border py-3 text-body-lg text-text-2"
            >
              {t("Checking this account with Paystack…")}
            </div>
          ) : null}
          {resolution.phase === "resolved" ? (
            <div
              role="status"
              data-testid="resolved-name"
              className="flex items-center gap-3 border-b border-border py-3 text-body-lg text-text"
            >
              <Check size={20} aria-hidden className="text-success" />
              {t("Account name:")} {resolution.resolution.account_name}
            </div>
          ) : null}
          {failedMessage ? (
            <div
              role="alert"
              data-testid="resolution-error"
              className="flex items-start gap-3 border-b border-border py-3 text-body-lg text-text"
            >
              <CircleAlert
                size={20}
                aria-hidden
                className="mt-0.5 shrink-0 text-error"
              />
              {failedMessage}
            </div>
          ) : null}
          {payout.attachError ? (
            <p role="alert" className="text-caption text-error">
              {payout.attachError}
            </p>
          ) : null}
          {unavailable ? null : resolution.phase === "failed" ? (
            <Button
              key="try-again"
              type="button"
              kind="primary"
              onClick={payout.reset}
              className="w-full"
            >
              {t("Try Again")}
            </Button>
          ) : resolution.phase === "resolved" ? (
            <Button
              key="confirm"
              type="submit"
              kind="primary"
              loading={payout.attaching}
              className="w-full"
            >
              {t("Confirm Account")}
            </Button>
          ) : (
            <Button
              key="continue"
              type="submit"
              kind={ready ? "primary" : "secondary"}
              disabled={!ready}
              loading={resolution.phase === "resolving"}
              className={clsx("w-full")}
            >
              {t("Continue")}
            </Button>
          )}
          {payout.exhausted && resolution.phase === "failed" ? (
            <a
              href={SUPPORT_URL}
              target="_blank"
              rel="noreferrer"
              className="cursor-pointer self-center text-body-lg font-semibold text-link hover:underline"
            >
              {t("Contact Support")}
            </a>
          ) : null}
        </form>
      )}
    </section>
  );
}
