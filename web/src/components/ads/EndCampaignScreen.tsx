"use client";

// AD14 · Campaign End: what ending a campaign does, then End Campaign or
// Keep Running.
import {
  CircleAlert,
  CreditCard,
  Eye,
  ChartNoAxesColumn,
} from "@/components/icons";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Button } from "@/components/ui/Button";
import { useAdCampaign } from "@/controllers/use-ads";
import { formatMoney } from "@/lib/format";
import { AdsBody, AdsPage, IconList } from "./AdsPage";
import { AdsStateMessage } from "./AdsStateMessage";
import { ReviewSkeleton } from "./AdsSkeleton";
import { CampaignRow } from "./CampaignRow";
import { remainderMinor } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";
import { PageState } from "@/components/dashboard/page-scaffold";

const ADS_HOME = "/dashboard/ads";

export function EndCampaignScreen({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const { state, reload, act, acting, actionError } = useAdCampaign(id);
  const page = {
    title: N_("End Campaign"),
    backHref: `${ADS_HOME}/${id}`,
    backLabel: N_("Back to the campaign"),
  };

  if (state.status === "loading") {
    return (
      <AdsPage testId="end-campaign" state="loading" {...page}>
        <AdsBody>
          <ReviewSkeleton />
        </AdsBody>
      </AdsPage>
    );
  }
  if (state.status === "error") {
    return (
      <AdsPage testId="end-campaign" state="error" {...page}>
        <PageState>
          <AdsStateMessage
            kind={state.offline ? "offline" : "error"}
            title={t("Couldn’t load this campaign")}
            body={t("Check your connection and try again.")}
            actionLabel={t("Try Again")}
            onAction={reload}
          />
        </PageState>
      </AdsPage>
    );
  }
  if (state.status === "denied") {
    return (
      <AdsPage testId="end-campaign" state="denied" {...page}>
        <PageState>
          <AdsStateMessage
            kind="denied"
            title={t("This campaign isn’t available")}
            body={t(
              "It may have been removed, or it belongs to another account.",
            )}
            actionLabel={t("Back to Campaigns")}
            actionHref={ADS_HOME}
          />
        </PageState>
      </AdsPage>
    );
  }

  const { campaign } = state.data;
  const refund = remainderMinor(campaign);
  const endable =
    campaign.status === "active" ||
    campaign.status === "paused" ||
    campaign.status === "scheduled" ||
    campaign.status === "budget_used";

  const end = async () => {
    const next = await act("end");
    if (next) router.push(`${ADS_HOME}/${id}`);
  };

  return (
    <AdsPage
      testId="end-campaign"
      state={acting === "end" ? "ending" : "ready"}
      {...page}
    >
      {endable ? (
        <AdsBody
          aside={
            <IconList
              className="mt-6 lg:mt-0"
              title={t("If You End It")}
              items={[
                {
                  icon: <Eye size={20} aria-hidden />,
                  text: N_("Your ad stops showing right away"),
                },
                {
                  icon: <CreditCard size={20} aria-hidden />,
                  text:
                    refund > 0
                      ? tNow(
                          "Unspent {money} is refunded to your original payment method within 1 business day.",
                          { money: formatMoney(refund, campaign.currency) },
                        )
                      : tNow("Nothing is left to refund."),
                },
                {
                  icon: <ChartNoAxesColumn size={20} aria-hidden />,
                  text: N_("Results stay in your ads manager"),
                },
              ]}
            />
          }
          actions={
            <>
              <div className="mx-auto mt-4 flex w-full max-w-[336px] items-center gap-3 border-b border-border px-1 pb-3 md:mx-0 md:max-w-none md:px-0 lg:mt-8">
                <CircleAlert
                  size={20}
                  className="shrink-0 text-warn"
                  aria-hidden
                />
                <div className="flex flex-col">
                  <p className="text-body font-semibold text-text">
                    {t("You cannot restart an ended campaign")}
                  </p>
                  <p className="text-caption text-text-2">
                    {t("You can copy it into a new campaign any time.")}
                  </p>
                </div>
              </div>
              {actionError ? (
                <p
                  role="alert"
                  className="mt-4 text-center text-caption font-semibold text-error"
                >
                  {actionError}
                </p>
              ) : null}
              <div className="mt-8 flex flex-col gap-2">
                <Button
                  kind="destructive"
                  loading={acting === "end"}
                  onClick={() => void end()}
                >
                  {actionError ? t("Try Again") : t("End Campaign")}
                </Button>
                <Link
                  href={`${ADS_HOME}/${campaign.id}`}
                  className="inline-flex h-12 cursor-pointer items-center justify-center rounded-card bg-raised text-body font-bold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
                >
                  {t("Keep Running")}
                </Link>
              </div>
            </>
          }
        >
          <CampaignRow
            campaign={campaign}
            href={`${ADS_HOME}/${campaign.id}`}
            className="px-0 md:-ms-3"
          />
        </AdsBody>
      ) : (
        <>
          <div className="md:mt-6">
            <CampaignRow
              campaign={campaign}
              href={`${ADS_HOME}/${campaign.id}`}
              className="px-0 md:-ms-3"
            />
          </div>
          <PageState>
            <AdsStateMessage
              kind="empty"
              title={t("This campaign has already ended")}
              body={t("There is nothing left to end.")}
              actionLabel={t("Back to the Campaign")}
              actionHref={`${ADS_HOME}/${campaign.id}`}
            />
          </PageState>
        </>
      )}
    </AdsPage>
  );
}
