"use client";

// The state of Become a Designer and Payout Account for an account aged 13 to
// 17: designers and payouts are 18 and over, as Live and Ads are. It says why
// and offers the one way out, so no control on the screen can fail.
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { Lock } from "@/components/icons";
import { useT } from "@/i18n/I18nProvider";
import { SETTINGS_HOME } from "./settings-nav";

export function DesignerAgeBlocked() {
  const t = useT();
  return (
    <div data-testid="designer-age-blocked" className="flex flex-1">
      <AdsStateMessage
        className="flex-1 justify-center"
        bodyClassName="max-w-[320px]"
        kind="denied"
        icon={Lock}
        title={t("Designer accounts are for people aged 18 and over")}
        body={t(
          "You keep your customer, model and creator roles. Designer accounts and payouts open when you turn 18.",
        )}
        actionLabel={t("Back to Settings")}
        actionHref={SETTINGS_HOME}
      />
    </div>
  );
}
