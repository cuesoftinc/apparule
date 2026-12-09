"use client";

// Request Banner — Figma 278:1463: who wrote, that you do not follow each
// other, what is held until you accept (links and images), that declining
// mutes for 30 days, then Accept and Decline (D71). In a bar 560 px wide or
// more (a tablet or desktop chat) the actions sit to the right at button size.
import { Lock } from "lucide-react";
import type { AccountRef } from "@/models";
import { Button } from "@/components/ui/Button";
import { Face } from "./parts";
import { useT } from "@/i18n/I18nProvider";

export function RequestBar({
  from,
  working,
  onAccept,
  onDecline,
}: {
  from: AccountRef;
  working: boolean;
  onAccept: () => void;
  onDecline: () => void;
}) {
  const t = useT();
  return (
    <section
      aria-label={t("Message request")}
      data-testid="request-bar"
      className="@container flex shrink-0 flex-col border-t border-border bg-bg px-4 pb-7 pt-4"
    >
      <div className="flex flex-col gap-3 @[560px]:flex-row @[560px]:items-center @[560px]:gap-6">
        <div className="flex min-w-0 flex-col gap-3 @[560px]:flex-1">
          <div className="flex items-center gap-3">
            <Face src={from.avatar_url} name={from.display_name} size={44} />
            <div className="flex min-w-0 flex-col gap-0.5">
              <p className="truncate text-body font-semibold text-text">
                {from.display_name}
              </p>
              <p className="text-micro text-text-2">
                {t("You do not follow each other")}
              </p>
            </div>
          </div>
          <div className="flex flex-col gap-1">
            <p className="flex items-start gap-2 text-micro text-text-2">
              <Lock size={16} aria-hidden className="shrink-0" />

              {t(
                "Links and images are held until you accept. Keep payments in Apparule.",
              )}
            </p>
            <p className="text-micro text-text-2">
              {t("Declining mutes this person for 30 days.")}
            </p>
          </div>
        </div>
        <div
          data-request-actions=""
          className="flex items-start gap-2 @[560px]:w-[296px] @[560px]:shrink-0"
        >
          <Button
            kind="gradient-primary"
            className="h-[52px] flex-1 rounded-card px-5 @[560px]:h-11"
            loading={working}
            onClick={onAccept}
          >
            {t("Accept")}
          </Button>
          <Button
            kind="tonal"
            className="h-[52px] flex-1 rounded-card px-5 @[560px]:h-11"
            disabled={working}
            onClick={onDecline}
          >
            {t("Decline")}
          </Button>
        </div>
      </div>
    </section>
  );
}
