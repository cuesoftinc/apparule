"use client";

// Payout Account (B8, C13): bank Select and account number with the Paystack
// resolution states (resolving, resolved name, mismatch, failed after 3
// tries), then Confirm Account attaches it. Render-only over usePayoutAccount.
// The banks are the API's for the profile's own country: with no country the
// pane asks for one, and where payouts do not reach yet it says so.
import { useCallback, useEffect, useState } from "react";
import clsx from "clsx";
import { useRouter } from "next/navigation";
import { AlertCircle, Check } from "lucide-react";
import { useAuth } from "@/auth/AuthContext";
import { payoutsAvailable } from "@/models";
import {
  SUPPORT_URL,
  usePayoutAccount,
} from "@/controllers/use-payout-account";
import { Button } from "@/components/ui/Button";
import { Select } from "@/components/ui/Select";
import { useToasts } from "../toast-context";
import type { PayoutBanks } from "@/models";
import { designerRepo } from "@/models/repositories/designer-repo";
import {
  Bone,
  FormSkeleton,
  LineField,
  lineInputClass,
  PaneError,
  PaneHeader,
} from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";

type BanksState =
  | { phase: "loading" }
  | { phase: "failed" }
  | { phase: "ready"; banks: PayoutBanks };

/** The country's English name, from the browser's own region names. */
function countryName(code: string): string {
  try {
    return new Intl.DisplayNames(["en"], { type: "region" }).of(code) ?? code;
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
        <Button kind="gradient-primary" onClick={action.onClick}>
          {action.label}
        </Button>
      ) : null}
    </div>
  );
}

function ResolvingSkeleton() {
  return (
    <div
      role="status"
      aria-busy="true"
      aria-label="Checking this account with Paystack"
      className="flex flex-1 flex-col gap-4"
    >
      <div className="flex max-w-[361px] flex-col gap-5">
        <div className="flex flex-col gap-2">
          <Bone className="h-3 w-20 rounded-pill" />
          <div className="h-[52px] rounded-xl border border-border" />
        </div>
        <div className="flex flex-col gap-2">
          <Bone className="h-3 w-32 rounded-pill" />
          <div className="h-[52px] rounded-xl border border-border" />
        </div>
        <div className="flex items-center gap-3">
          <Bone className="size-5 shrink-0 rounded-pill" />
          <Bone className="h-3 w-[200px] rounded-pill" />
        </div>
      </div>
    </div>
  );
}

export function PayoutAccountPane() {
  const { account, refreshAccount } = useAuth();
  const router = useRouter();
  const { showToast } = useToasts();
  const payout = usePayoutAccount();
  const [where, setWhere] = useState<BanksState>({ phase: "loading" });
  const [picked, setPicked] = useState<string | null>(null);
  const [accountNumber, setAccountNumber] = useState("");
  const digits = accountNumber.replace(/\D/g, "").slice(0, 10);
  const ready = digits.length === 10;
  const { resolution } = payout;
  const unavailable = resolution.phase === "unavailable";
  const busy =
    resolution.phase === "resolving" || payout.attaching || unavailable;
  const designer = account?.designer.enabled ?? false;
  const neverPaid = !payoutsAvailable(account);
  const banks =
    where.phase === "ready" && where.banks.available ? where.banks.items : [];
  const options = banks.map((b) => ({ value: b.code, label: b.name }));
  const bankCode = picked ?? options[0]?.value ?? "";

  const fetchBanks = useCallback(
    () =>
      designerRepo.banks().then(
        (banks) => setWhere({ phase: "ready", banks }),
        () => setWhere({ phase: "failed" }),
      ),
    [],
  );
  useEffect(() => {
    if (designer && !neverPaid) void fetchBanks();
  }, [designer, neverPaid, fetchBanks]);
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
    showToast({ kind: "success", message: "Payout account saved" });
    router.push("/dashboard/earnings");
  };

  const failedMessage =
    resolution.phase === "unavailable"
      ? resolution.message
      : resolution.phase === "failed"
        ? payout.exhausted
          ? "We couldn't verify this account after 3 tries."
          : resolution.message
        : null;

  return (
    <section
      aria-label="Payout Account"
      className="flex min-w-0 flex-1 flex-col"
      data-testid="payout-pane"
    >
      <PaneHeader
        title="Payout Account"
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {!designer ? (
        <div className="flex flex-1 flex-col items-center justify-center gap-3 px-6 py-16 text-center">
          <p className="text-body text-text-2">
            Payouts are for designer profiles. Become a designer to add a bank
            account.
          </p>
          <Button
            kind="gradient-primary"
            onClick={() => router.push("/dashboard/settings/designer")}
          >
            Become a Designer
          </Button>
        </div>
      ) : neverPaid ? (
        <div
          role="status"
          data-testid="payouts-unavailable"
          className="flex items-start gap-3 border-b border-border px-4 py-3 text-body-lg text-text"
        >
          <AlertCircle
            size={20}
            aria-hidden
            className="mt-0.5 shrink-0 text-text-2"
          />
          Payout details can&apos;t be added to this account.
        </div>
      ) : where.phase === "loading" ? (
        <FormSkeleton fields={2} />
      ) : where.phase === "failed" ? (
        <PaneError title="Your banks couldn’t be loaded" onRetry={retryBanks} />
      ) : !where.banks.available && !where.banks.country ? (
        <Unavailable
          title="Add your country to set up payouts"
          body="Payouts go to a bank in the country on your profile."
          action={{
            label: "Edit Location",
            onClick: () => router.push("/dashboard/settings/location"),
          }}
        />
      ) : !where.banks.available ? (
        <Unavailable
          title={`Payouts aren’t available in ${countryName(where.banks.country)} yet`}
          body="Your looks and requests work as usual."
        />
      ) : (
        <form
          className="flex flex-1 flex-col gap-3 px-4 pb-8 pt-2"
          onSubmit={(e) => {
            e.preventDefault();
            if (resolution.phase === "resolved") void confirm();
            else if (ready && !busy) {
              void payout.resolve(bankCode, digits);
            }
          }}
        >
          {resolution.phase === "resolving" ? (
            <ResolvingSkeleton />
          ) : (
            <>
              <p className="text-body-lg text-text-2">
                {where.banks.country === "NG"
                  ? "Payouts go to a Nigerian bank account in your verified name. We check it with Paystack."
                  : "Payouts go to a bank account in your verified name. We check it with Paystack."}
              </p>
              <LineField label="Bank">
                {() => (
                  <Select
                    variant="line"
                    aria-label="Bank"
                    options={options}
                    value={bankCode}
                    disabled={busy}
                    onValueChange={(v) => edit(() => setPicked(v))}
                  />
                )}
              </LineField>
              <LineField
                label="Account Number"
                helper={digits.length === 0 ? "10 digits" : undefined}
              >
                {({ id, describedBy }) => (
                  <input
                    id={id}
                    aria-describedby={describedBy}
                    inputMode="numeric"
                    autoComplete="off"
                    value={digits}
                    disabled={busy}
                    onChange={(e) =>
                      edit(() => setAccountNumber(e.target.value))
                    }
                    className={lineInputClass()}
                  />
                )}
              </LineField>

              {resolution.phase === "resolved" ? (
                <div
                  role="status"
                  data-testid="resolved-name"
                  className="flex items-center gap-3 border-b border-border py-3 text-body-lg text-text"
                >
                  <Check size={20} aria-hidden className="text-success" />
                  Account name: {resolution.resolution.account_name}
                </div>
              ) : null}
              {failedMessage ? (
                <div
                  role="alert"
                  data-testid="resolution-error"
                  className="flex items-start gap-3 border-b border-border py-3 text-body-lg text-text"
                >
                  <AlertCircle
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
            </>
          )}
          {unavailable ? null : resolution.phase === "failed" ? (
            <Button
              key="try-again"
              type="button"
              kind="gradient-primary"
              onClick={payout.reset}
              className="w-full"
            >
              Try Again
            </Button>
          ) : resolution.phase === "resolved" ? (
            <Button
              key="confirm"
              type="submit"
              kind="gradient-primary"
              loading={payout.attaching}
              className="w-full"
            >
              Confirm Account
            </Button>
          ) : (
            <Button
              key="continue"
              type="submit"
              kind={ready ? "gradient-primary" : "quiet"}
              disabled={!ready}
              loading={resolution.phase === "resolving"}
              className={clsx(
                "w-full",
                resolution.phase === "resolving" && "mt-auto md:mt-0",
              )}
            >
              Continue
            </Button>
          )}
          {payout.exhausted && resolution.phase === "failed" ? (
            <a
              href={SUPPORT_URL}
              target="_blank"
              rel="noreferrer"
              className="cursor-pointer self-center text-body-lg font-semibold text-link hover:underline"
            >
              Contact Support
            </a>
          ) : null}
        </form>
      )}
    </section>
  );
}
