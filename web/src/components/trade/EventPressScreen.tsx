"use client";

// Press at one event: a press account asks for a pass, the host approves or
// declines the requests.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Newspaper } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { TextLine } from "@/components/dashboard/settings/TradeParts";
import { useEventPress } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { AccreditationState } from "@/models/entities/trade";
import { ErrorState } from "@/components/ui/ErrorState";

const STATE_KEY: Record<AccreditationState, string> = {
  requested: "accreditationRequested",
  approved: "accreditationApproved",
  declined: "accreditationDeclined",
  withdrawn: "accreditationWithdrawn",
};

export function EventPressScreen({ id }: { id: string }) {
  const t = useT();
  const router = useRouter();
  const press = useEventPress(id);
  const [note, setNote] = useState("");
  const [sent, setSent] = useState(false);
  const back = () => router.push(`/dashboard/events/${encodeURIComponent(id)}`);
  return (
    <section
      aria-label={t("pressAccreditationsTitle")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="event-press"
    >
      <PageHeader
        title={t("pressAccreditationsTitle")}
        back={{ onBack: back }}
      />
      {press.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : press.state.status !== "ready" ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={press.reload}
        />
      ) : press.isHost ? (
        <div className="flex flex-col pb-6">
          {press.failure ? (
            <div className="px-page pt-2">
              <Banner tone="warn">{t("webPassDecisionFailed")}</Banner>
            </div>
          ) : null}
          {press.items.length === 0 ? (
            <p className="px-page pt-2 text-body text-text-2">
              {t("pressAccreditationsEmpty")}
            </p>
          ) : (
            press.items.map((pass) => (
              <div key={pass.id} data-testid="accreditation-row">
                <SettingsRow
                  icon={Newspaper}
                  title={
                    pass.press?.outlet ??
                    pass.press?.person.display_name ??
                    pass.id
                  }
                  subtitle={[
                    pass.press?.person.display_name,
                    pass.press?.verification?.status === "verified"
                      ? t("verificationVerified")
                      : t("verificationUnverified"),
                    pass.note,
                  ]
                    .filter(Boolean)
                    .join(" · ")}
                  value={t(STATE_KEY[pass.state])}
                  wrapSubtitle
                  chevron={false}
                />
                {pass.state === "requested" ? (
                  <div className="flex gap-2 px-page pb-2">
                    <Button
                      size="sm"
                      loading={press.busy}
                      onClick={() => void press.decide(pass.id, true)}
                    >
                      {t("pressApprove")}
                    </Button>
                    <Button
                      size="sm"
                      kind="secondary"
                      loading={press.busy}
                      onClick={() => void press.decide(pass.id, false)}
                    >
                      {t("pressDecline")}
                    </Button>
                  </div>
                ) : null}
              </div>
            ))
          )}
        </div>
      ) : (
        <div className="flex flex-col gap-3 px-page pb-6 pt-2">
          {sent ? <Banner tone="info">{t("pressRequestSent")}</Banner> : null}
          {press.failure ? (
            <Banner tone="warn">
              {press.failure === "age"
                ? t("rolesAdultOnly")
                : t("pressRequestFailed")}
            </Banner>
          ) : null}
          <TextLine
            label={t("pressRequestNote")}
            value={note}
            onChange={setNote}
            maxLength={500}
            multiline
          />
          <Button
            loading={press.busy}
            onClick={async () => {
              if (await press.request(note.trim())) setSent(true);
            }}
          >
            {t("pressRequestSend")}
          </Button>
        </div>
      )}
    </section>
  );
}
