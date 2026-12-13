"use client";

// Press account: outlet details, the staff check and its badge, the passes
// asked for and the early access replays.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Newspaper, Play, X } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { usePress } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { AccreditationState, PressProfile } from "@/models/entities/trade";
import { RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import {
  RoleOffNotice,
  TextLine,
  VerificationBlock,
  useRoleNoAccess,
} from "./TradeParts";
import { ErrorState } from "@/components/ui/ErrorState";

const STATE_KEY: Record<AccreditationState, string> = {
  requested: "accreditationRequested",
  approved: "accreditationApproved",
  declined: "accreditationDeclined",
  withdrawn: "accreditationWithdrawn",
};

function PressForm({ initial }: { initial: PressProfile | null }) {
  const t = useT();
  const router = useRouter();
  const press = usePress();
  const [outlet, setOutlet] = useState(initial?.outlet ?? "");
  const [url, setUrl] = useState(initial?.outlet_url ?? "");
  const [role, setRole] = useState(initial?.job_title ?? "");
  const [country, setCountry] = useState(initial?.country ?? "");
  const [bio, setBio] = useState(initial?.bio ?? "");
  const [missing, setMissing] = useState(false);
  const profile = press.profile ?? initial;
  return (
    <div className="flex flex-col pb-6">
      {profile ? null : <RoleOffNotice role={t("pressTitle")} />}
      <p className="px-page pt-2 text-body text-text-2">{t("pressIntro")}</p>
      {press.failure ? (
        <div className="px-page pt-2">
          <Banner tone="warn">
            {press.failure === "age"
              ? t("rolesAdultOnly")
              : t("pressSaveFailed")}
          </Banner>
        </div>
      ) : null}
      <div className="flex flex-col gap-3 px-page pt-3">
        <TextLine
          label={t("pressOutlet")}
          value={outlet}
          onChange={setOutlet}
          maxLength={120}
          error={
            missing && !outlet.trim() ? t("pressOutletRequired") : undefined
          }
        />
        <TextLine
          label={t("pressOutletUrl")}
          value={url}
          onChange={setUrl}
          type="url"
        />
        <TextLine
          label={t("pressJobTitle")}
          value={role}
          onChange={setRole}
          maxLength={80}
        />
        <TextLine
          label={t("pressCountry")}
          value={country}
          onChange={setCountry}
        />
        <TextLine
          label={t("pressBio")}
          value={bio}
          onChange={setBio}
          maxLength={600}
          multiline
        />
        <Button
          loading={press.busy}
          onClick={() => {
            if (!outlet.trim()) return setMissing(true);
            setMissing(false);
            void press.save({
              outlet: outlet.trim(),
              outlet_url: url.trim(),
              job_title: role.trim(),
              country: country.trim(),
              bio: bio.trim(),
            });
          }}
        >
          {profile
            ? t("pressSave")
            : t("Turn On {role}", { role: t("pressTitle") })}
        </Button>
      </div>
      {profile ? (
        <>
          <VerificationBlock
            key={profile.verification.status}
            verification={profile.verification}
            busy={press.busy}
            onRequest={press.requestVerification}
          />
          <GroupTitle>{t("pressPassesSection")}</GroupTitle>
          {press.passes.length === 0 ? (
            <p className="px-page text-body text-text-2">
              {t("pressPassesEmpty")}
            </p>
          ) : (
            press.passes.map((pass) => (
              <SettingsRow
                key={pass.id}
                icon={Newspaper}
                title={pass.event?.title ?? pass.event_id}
                subtitle={
                  pass.pass_code
                    ? t("pressPassCode", { code: pass.pass_code })
                    : t(STATE_KEY[pass.state])
                }
                value={t(STATE_KEY[pass.state])}
                chevron={false}
              />
            ))
          )}
          <SettingsRow
            icon={Play}
            title={t("pressEarlyAccess")}
            subtitle={t("pressEarlyAccessMeta")}
            onClick={() => router.push("/dashboard/press/replays")}
          />
          <SettingsRow
            icon={X}
            title={t("pressLeave")}
            danger
            chevron={false}
            onClick={() => void press.leave()}
          />
        </>
      ) : null}
    </div>
  );
}

export function PressPane() {
  const t = useT();
  const router = useRouter();
  const press = usePress();
  const noAccess = useRoleNoAccess(
    t("Press accounts are for people aged 18 and over"),
    press.profile !== null,
  );
  return (
    <section
      aria-label={t("pressTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="press-pane"
    >
      <PageHeader
        title={t("pressTitle")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {noAccess ? (
        noAccess
      ) : press.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : press.state.status !== "ready" ? (
        <ErrorState
          fill
          title={t("pressLoadFailedTitle")}
          onRetry={press.reload}
        />
      ) : (
        <PressForm initial={press.profile} />
      )}
    </section>
  );
}
