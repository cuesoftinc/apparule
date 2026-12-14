"use client";

// One step of the new campaign: the header, the four progress bars, the
// "Step n of 4" caption and the step's body, or the step's own loading,
// failure and no-access message while the rate card is not ready.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import clsx from "clsx";
import { Megaphone } from "@/components/icons";
import { usePathname } from "next/navigation";
import type { ReactNode } from "react";
import { useAdDraft } from "@/controllers/use-ad-draft";
import { AdsStateMessage } from "./AdsStateMessage";
import { FormSkeleton } from "./AdsSkeleton";
import { stepIndexFor } from "./NewCampaignShell";
import { AD_STEPS, stepHref } from "./StepRail";
import { useT } from "@/i18n/I18nProvider";

const ERROR_TITLES = [
  "Couldn’t load your posts",
  "Couldn’t load audiences",
  "Couldn’t load budget options",
  "Couldn’t load your summary",
];

/**
 * A step's empty, error or no-access message: from 744 centred in the space
 * the step column leaves under its caption (the phone keeps it in the flow).
 */
export function StepState({ children }: { children: ReactNode }) {
  return (
    <div
      data-step-state=""
      className="md:flex md:flex-1 md:flex-col md:items-center md:justify-center"
    >
      {children}
    </div>
  );
}

export function AdsStepFrame({
  loading = false,
  error = false,
  onRetry,
  children,
}: {
  /** The step's own data is still loading. */
  loading?: boolean;
  /** The step's own data failed. */
  error?: boolean;
  onRetry?: () => void;
  children: ReactNode;
}) {
  const t = useT();
  const index = stepIndexFor(usePathname());
  const step = AD_STEPS[index];
  const { rate, reloadRate } = useAdDraft();
  const back =
    index === 0 ? "/dashboard/ads" : stepHref(AD_STEPS[index - 1].key);

  let body: ReactNode = children;
  if (rate.status === "loading" || (loading && rate.status === "ready")) {
    body = (
      <div className="mt-8">
        <FormSkeleton rows={index === 3 ? 4 : 3} />
      </div>
    );
  } else if (rate.status === "error" || error) {
    body = (
      <StepState>
        <AdsStateMessage
          kind={rate.status === "error" && rate.offline ? "offline" : "error"}
          title={ERROR_TITLES[index]}
          body={t("Check your connection and try again.")}
          actionLabel={t("Try Again")}
          onAction={rate.status === "error" ? reloadRate : onRetry}
        />
      </StepState>
    );
  } else if (rate.status === "denied") {
    body = (
      <StepState>
        {rate.reason === "minor" ? (
          <AdsStateMessage
            kind="denied"
            title={t("Ads aren’t available for your account")}
            body={t("Ads are for accounts aged 18 and over.")}
          />
        ) : (
          <AdsStateMessage
            kind="denied"
            icon={Megaphone}
            title={t("Ads are for designers and brands")}
            body={t(
              "Switch to a designer or brand account to promote your work.",
            )}
            actionLabel={t("Switch Account")}
            actionHref="/dashboard/settings"
          />
        )}
      </StepState>
    );
  }

  return (
    <div data-testid="ad-step" data-step={step.key} className="contents">
      <PageHeader
        title={t("New Campaign")}
        back={{
          href: back,
          label:
            index === 0 ? t("Back to campaigns") : t("Back to the last step"),
        }}
        className="lg:col-span-2 lg:row-start-1"
      />
      <div className="flex min-w-0 flex-col md:mt-6 md:flex-1 lg:col-start-2 lg:row-start-2">
        <div className="mt-5 flex gap-2 md:mt-0" aria-hidden>
          {AD_STEPS.map((s, i) => (
            <span
              key={s.key}
              className={clsx(
                "h-[3px] flex-1 rounded-pill",
                i <= index ? "bg-accent" : "bg-border",
              )}
            />
          ))}
        </div>
        <p className="mt-2 text-body text-text-2">
          {t("Step")} {index + 1} {t("of 4 ·")} {step.caption}
        </p>
        <div className="max-w-[608px] md:flex md:max-w-none md:flex-1 md:flex-col">
          {body}
        </div>
      </div>
    </div>
  );
}
