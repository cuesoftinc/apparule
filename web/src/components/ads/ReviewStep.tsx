"use client";

// AD10 · Review and Pay: the summary of the campaign with its VAT line and
// the total, then "Submit for Review". The card is entered on Campaign
// Payment once the review has passed (flows/ads.md §5: nobody is charged for
// an ad that is rejected).
import { Bell } from "@/components/icons";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import {
  AGE_RANGES,
  budgetMinor,
  campaignInput,
  endsAtIso,
  startsAtIso,
  useAdDraft,
} from "@/controllers/use-ad-draft";
import { useCountries } from "@/controllers/use-countries";
import { countryOf, regionName } from "@/models/entities/reference";
import { ApiError } from "@/lib/api";
import { adsRepo } from "@/models/repositories/ads-repo";
import { AdsContinue } from "./AdsContinue";
import { AdsStateMessage } from "./AdsStateMessage";
import { AdsStepFrame, StepState } from "./AdsStepFrame";
import { CampaignThumb } from "./CampaignRow";
import { AD_STEPS, stepHref } from "./StepRail";
import { SummaryRows, amountRows } from "./AdSummary";
import {
  CTA_LABELS,
  formatClock,
  formatDateSpan,
  formatMoneyExact,
} from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

const KIND_LABEL = { feed: N_("Feed Post"), story: N_("Story") } as const;
const AUDIENCE_LABEL = {
  everyone: N_("Everyone"),
  followers: N_("Followers"),
  interests: N_("Interests"),
} as const;

function submitMessage(error: unknown): string {
  if (error instanceof ApiError) {
    if (error.code === "budget_too_low")
      return tNow("Your budget is under the minimum");
    if (error.code === "audience_invalid")
      return tNow("Pick a style or a region first");
    if (error.code === "validation_failed")
      return tNow("Check the dates: the ad starts at least an hour from now");
  }
  return tNow("Couldn’t submit");
}

export function ReviewStep() {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { draft, update, reset } = useAdDraft();
  const [submitting, setSubmitting] = useState(false);
  const [failure, setFailure] = useState<string | null>(null);

  const budget = budgetMinor(draft);
  const country = account?.profile_location?.country;
  const amounts =
    budget === null ? null : amountRows(budget, draft.currency, country);
  const ready = Boolean(draft.postId || draft.mediaId);
  const countries = useCountries();
  const place = draft.country
    ? (countryOf(countries, draft.country)?.name ?? regionName(draft.country))
    : tNow("Everywhere");
  const age = AGE_RANGES.find((a) => a.value === draft.ageRange)?.label;

  const submit = async () => {
    const input = campaignInput(draft);
    if (!input) return;
    setSubmitting(true);
    setFailure(null);
    try {
      let id = draft.campaignId;
      if (id) {
        await adsRepo.update(id, {
          name: input.name,
          creative: input.creative,
          placements: input.placements,
          audience: input.audience,
          budget_minor: input.budget_minor,
          starts_at: input.starts_at,
          ends_at: input.ends_at,
        });
      } else {
        const created = await adsRepo.create(input);
        id = created.id;
        update({ campaignId: id });
      }
      await adsRepo.submit(id);
      router.push(`/dashboard/ads/${id}/review`);
      reset();
    } catch (error) {
      setFailure(submitMessage(error));
      setSubmitting(false);
    }
  };

  if (!ready || !amounts) {
    return (
      <AdsStepFrame>
        <div
          data-testid="review-step"
          data-state="empty"
          className="md:flex md:flex-1 md:flex-col"
        >
          <h2 className="mt-9 text-title font-bold text-text">
            {AD_STEPS[3].title}
          </h2>
          <StepState>
            <AdsStateMessage
              kind="empty"
              title={t("Nothing to review yet")}
              body={t("Choose a look and a budget first.")}
              actionLabel={t("Choose a Look")}
              actionHref={stepHref("creative")}
            />
          </StepState>
        </div>
      </AdsStepFrame>
    );
  }

  return (
    <AdsStepFrame>
      <div data-testid="review-step">
        <h2 className="mt-9 text-title font-bold text-text">
          {AD_STEPS[3].title}
        </h2>
        <div className="mt-4 flex items-center gap-3 px-3 pb-3 md:px-0">
          <CampaignThumb src={draft.mediaUrl ?? undefined} alt="" />
          <span className="flex min-w-0 flex-col">
            <span className="truncate text-body-lg font-semibold text-text">
              {draft.headline}
            </span>
            <span className="text-caption text-text-2">
              {KIND_LABEL[draft.creativeKind]} {t("· Sponsored ·")}{" "}
              {CTA_LABELS[draft.cta]}
            </span>
          </span>
        </div>
        <SummaryRows
          className="border-t border-border"
          rows={[
            {
              label: N_("Audience"),
              value: `${AUDIENCE_LABEL[draft.audienceKind]} · ${place} · ${age ?? ""}`,
            },
            {
              label: N_("Dates"),
              value: `${formatDateSpan(startsAtIso(draft), endsAtIso(draft))}, ${formatClock(startsAtIso(draft))}`,
            },
            ...amounts.rows,
          ]}
        />
        <section
          aria-label={t("Total")}
          className="mx-auto mt-6 flex w-full max-w-[336px] flex-col gap-3 md:mx-0 md:max-w-none"
        >
          <div className="flex items-baseline justify-between">
            <span className="text-caption font-semibold text-text">
              {t("Total")}
            </span>
            <span className="tnum font-display text-title-lg font-semibold text-text">
              {formatMoneyExact(amounts.totalMinor, draft.currency)}
            </span>
          </div>
          <p className="text-micro text-text-2">
            {t(
              "You pay after the review passes. Nothing is charged for an ad that is not accepted.",
            )}
          </p>
        </section>
        {failure ? (
          <p
            role="alert"
            className="mt-4 text-center text-caption font-semibold text-error"
          >
            {failure}
          </p>
        ) : null}
        <div className="mx-auto mt-6 flex w-full max-w-[336px] items-center gap-3 border-b border-border px-1 pb-3 md:mx-0 md:max-w-none md:px-0">
          <Bell size={20} className="shrink-0 text-accent" aria-hidden />
          <div className="flex flex-col">
            <p className="text-body font-semibold text-text">
              {t("Ad review takes up to a day")}
            </p>
            <p className="text-caption text-text-2">
              {t("We check every ad before it runs.")}
            </p>
          </div>
        </div>
        <AdsContinue loading={submitting} onClick={() => void submit()}>
          {failure ? t("Try Again") : t("Submit for Review")}
        </AdsContinue>
      </div>
    </AdsStepFrame>
  );
}
