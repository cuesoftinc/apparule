"use client";

// AD11 · Campaign Review: the result of the check on one campaign.
import { ButtonLink } from "@/components/ui/Button";
import {
  Bell,
  Calendar,
  ChartNoAxesColumn,
  Check,
  CircleAlert,
  Eye,
  Megaphone,
  Pencil,
  Send,
  Shirt,
  Users,
} from "@/components/icons";
import { useAdReview } from "@/controllers/use-ads";
import type { AdCampaign, AdRejectionReason } from "@/models/entities/ads";
import { AdsStateMessage } from "./AdsStateMessage";
import { ReviewSkeleton } from "./AdsSkeleton";
import { AdsBody, AdsPage, IconList, ResultHeader } from "./AdsPage";
import { CampaignRow } from "./CampaignRow";
import { formatClock, formatDayMonth } from "./ads-format";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";
import { PageState } from "@/components/dashboard/page-scaffold";

const ADS_HOME = "/dashboard/ads";

const REASONS: Record<AdRejectionReason, string> = {
  not_fashion: N_("The picture does not show fashion work."),
  unsafe: N_("The picture or words are not safe for everyone."),
  misleading: N_("The words promise something the look cannot show."),
  prohibited_product: N_("The ad sells something we do not allow."),
  text_policy: N_("The words break our ad rules."),
  low_quality: N_("The picture is too blurry or too small."),
};

function ReviewBody({ campaign }: { campaign: AdCampaign }) {
  const t = useT();
  const row = (
    <CampaignRow
      campaign={campaign}
      href={`${ADS_HOME}/${campaign.id}`}
      className="px-0 md:-ms-3"
    />
  );
  if (campaign.status === "in_review" || campaign.status === "draft") {
    return (
      <AdsBody
        aside={
          <IconList
            className="mt-6 lg:mt-0"
            title={t("What We Check")}
            items={[
              {
                icon: <Shirt size={20} aria-hidden />,
                text: N_("The post shows fashion work"),
              },
              {
                icon: <Eye size={20} aria-hidden />,
                text: N_("The picture and words are clear and honest"),
              },
              {
                icon: <Users size={20} aria-hidden />,
                text: N_("The audience follows our ad rules"),
              },
            ]}
          />
        }
        actions={
          <div className="mt-8">
            {" "}
            <ButtonLink href={ADS_HOME} kind="secondary">
              {t("Back to Campaigns")}
            </ButtonLink>
          </div>
        }
      >
        {row}
        <ResultHeader
          tone="accent"
          icon={<Bell size={22} aria-hidden />}
          title={t("Under Review")}
          body={t("We check every ad before it runs. This takes up to a day.")}
        />
      </AdsBody>
    );
  }
  if (campaign.status === "rejected") {
    const reason = campaign.creative.rejection_reason;
    return (
      <AdsBody
        aside={
          <IconList
            className="mt-6 lg:mt-0"
            title={t("How to Fix It")}
            items={[
              {
                icon: <Pencil size={20} aria-hidden />,
                text: N_("Use a picture of your own work"),
              },
              {
                icon: <Eye size={20} aria-hidden />,
                text: N_("Remove logos you do not own"),
              },
              {
                icon: <Send size={20} aria-hidden />,
                text: N_("Send the ad again for review"),
              },
            ]}
          />
        }
        actions={
          <div className="mt-8">
            {" "}
            <ButtonLink href={ADS_HOME} kind="secondary">
              {t("Back to Campaigns")}
            </ButtonLink>
          </div>
        }
      >
        {row}
        <ResultHeader
          tone="error"
          icon={<CircleAlert size={22} aria-hidden />}
          title={t("Needs Changes")}
          body={t(
            "Something in this ad breaks our rules. Fix it and send it again.",
          )}
        >
          {reason ? (
            <p
              data-testid="rejection-reason"
              className="max-w-[300px] text-body font-semibold text-text"
            >
              {REASONS[reason]}
            </p>
          ) : null}
          <div className="mt-2 w-full max-w-[290px]">
            <ButtonLink href={`${ADS_HOME}/new/creative?edit=${campaign.id}`}>
              {t("Edit Ad")}
            </ButtonLink>
          </div>
        </ResultHeader>
      </AdsBody>
    );
  }
  if (campaign.status === "approved" && !campaign.paid) {
    return (
      <AdsBody
        aside={
          <IconList
            className="mt-6 lg:mt-0"
            title={t("What Happens Next")}
            items={[
              {
                icon: <Calendar size={20} aria-hidden />,
                text: N_("Pay the budget once to start your ad"),
              },
              {
                icon: <Megaphone size={20} aria-hidden />,
                text: N_("People see it labelled Sponsored"),
              },
              {
                icon: <ChartNoAxesColumn size={20} aria-hidden />,
                text: N_("Results appear here every day"),
              },
            ]}
          />
        }
        actions={
          <div className="mt-8">
            {" "}
            <ButtonLink href={`${ADS_HOME}/${campaign.id}/pay`}>
              {t("Pay Now")}
            </ButtonLink>
          </div>
        }
      >
        {row}
        <ResultHeader
          tone="success"
          icon={<Check size={22} aria-hidden />}
          title={t("Approved")}
          body={t("Your ad passed our check. Pay to schedule it to run.")}
        />
      </AdsBody>
    );
  }
  return (
    <AdsBody
      aside={
        <IconList
          className="mt-6 lg:mt-0"
          title={t("What Happens Next")}
          items={[
            {
              icon: <Calendar size={20} aria-hidden />,
              text: tNow("Your ad goes live on {dayMonth} at {clock}", {
                dayMonth: formatDayMonth(campaign.starts_at),
                clock: formatClock(campaign.starts_at),
              }),
            },
            {
              icon: <Megaphone size={20} aria-hidden />,
              text: N_("People see it labelled Sponsored"),
            },
            {
              icon: <ChartNoAxesColumn size={20} aria-hidden />,
              text: N_("Results appear here every day"),
            },
          ]}
        />
      }
      actions={
        <div className="mt-8">
          {" "}
          <ButtonLink href={`${ADS_HOME}/${campaign.id}`}>
            {t("View Campaign")}
          </ButtonLink>
        </div>
      }
    >
      {row}
      <ResultHeader
        tone="success"
        icon={<Check size={22} aria-hidden />}
        title={t("Approved")}
        body={t("Your ad passed our check and is scheduled to run.")}
      />
    </AdsBody>
  );
}

export function CampaignReviewScreen({ id }: { id: string }) {
  const t = useT();
  const { state, campaign, reload } = useAdReview(id);
  const page = {
    title: N_("Campaign Review"),
    backHref: ADS_HOME,
    backLabel: N_("Back to campaigns"),
  };

  if (state.status === "loading") {
    return (
      <AdsPage testId="campaign-review" state="loading" {...page}>
        <AdsBody>
          <ReviewSkeleton />
        </AdsBody>
      </AdsPage>
    );
  }
  if (state.status === "error") {
    return (
      <AdsPage testId="campaign-review" state="error" {...page}>
        <PageState>
          <AdsStateMessage
            kind={state.offline ? "offline" : "error"}
            title={t("Couldn’t load the review")}
            body={t("Check your connection and try again.")}
            actionLabel={t("Try Again")}
            onAction={reload}
          />
        </PageState>
      </AdsPage>
    );
  }
  if (state.status === "denied" || !campaign) {
    return (
      <AdsPage testId="campaign-review" state="denied" {...page}>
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
  return (
    <AdsPage testId="campaign-review" state={campaign.status} {...page}>
      <ReviewBody campaign={campaign} />
    </AdsPage>
  );
}
