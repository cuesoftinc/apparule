"use client";

// Buyer account: store details, the staff check and the way into inquiries.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Pressable } from "@/components/ui/Pressable";
import { useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { MessageSquare, Package, X } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { useBuyer } from "@/controllers/use-trade";
import { useT } from "@/i18n/I18nProvider";
import type { BuyerProfile, StoreType } from "@/models/entities/trade";
import { RowsSkeleton } from "./PaneParts";
import { SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import {
  RoleOffNotice,
  TextLine,
  VerificationBlock,
  useRoleNoAccess,
} from "./TradeParts";
import { ErrorState } from "@/components/ui/ErrorState";

function BuyerForm({ initial }: { initial: BuyerProfile | null }) {
  const t = useT();
  const router = useRouter();
  const buyer = useBuyer();
  const [name, setName] = useState(initial?.store_name ?? "");
  const [type, setType] = useState<StoreType>(
    initial?.store_type ?? "boutique",
  );
  const [city, setCity] = useState(initial?.city ?? "");
  const [country, setCountry] = useState(initial?.country ?? "");
  const [website, setWebsite] = useState(initial?.website ?? "");
  const [about, setAbout] = useState(initial?.about ?? "");
  const [missing, setMissing] = useState(false);
  const profile = buyer.profile ?? initial;
  return (
    <div className="flex flex-col pb-6">
      {profile ? null : <RoleOffNotice role={t("buyerTitle")} />}
      <p className="px-page pt-2 text-body text-text-2">{t("buyerIntro")}</p>
      {buyer.failure ? (
        <div className="px-page pt-2">
          <Banner tone="warn">
            {buyer.failure === "age"
              ? t("rolesAdultOnly")
              : t("buyerSaveFailed")}
          </Banner>
        </div>
      ) : null}
      <div className="flex flex-col gap-3 px-page pt-3">
        <TextLine
          label={t("buyerStoreName")}
          value={name}
          onChange={setName}
          maxLength={120}
          error={
            missing && !name.trim() ? t("buyerStoreNameRequired") : undefined
          }
        />
        <div
          role="radiogroup"
          aria-label={t("buyerStoreType")}
          className="flex gap-2"
        >
          {(["boutique", "retail_buyer"] as const).map((value) => (
            <Pressable
              key={value}
              type="button"
              role="radio"
              aria-checked={type === value}
              onClick={() => setType(value)}
              className={clsx(
                "h-10 cursor-pointer rounded-pill border px-page text-body transition-colors duration-120 ease-standard motion-reduce:transition-none",
                type === value
                  ? "border-accent-start text-text"
                  : "border-border text-text-2 hover:bg-hover",
              )}
            >
              {value === "boutique"
                ? t("buyerTypeBoutique")
                : t("buyerTypeRetail")}
            </Pressable>
          ))}
        </div>
        <TextLine label={t("buyerCity")} value={city} onChange={setCity} />
        <TextLine
          label={t("buyerCountry")}
          value={country}
          onChange={setCountry}
        />
        <TextLine
          label={t("buyerWebsite")}
          value={website}
          onChange={setWebsite}
          type="url"
        />
        <TextLine
          label={t("buyerAbout")}
          value={about}
          onChange={setAbout}
          maxLength={600}
          multiline
        />
        <Button
          loading={buyer.busy}
          onClick={() => {
            if (!name.trim()) return setMissing(true);
            setMissing(false);
            void buyer.save({
              store_name: name.trim(),
              store_type: type,
              city: city.trim(),
              country: country.trim(),
              website: website.trim(),
              about: about.trim(),
            });
          }}
        >
          {profile
            ? t("pressSave")
            : t("Turn On {role}", { role: t("buyerTitle") })}
        </Button>
      </div>
      {profile ? (
        <>
          <VerificationBlock
            key={profile.verification.status}
            verification={profile.verification}
            busy={buyer.busy}
            onRequest={buyer.requestVerification}
          />
          <SettingsRow
            icon={MessageSquare}
            title={t("inquiriesTitle")}
            subtitle={t("buyerInquiriesMeta")}
            onClick={() => router.push("/dashboard/settings/inquiries")}
          />
          <SettingsRow
            icon={Package}
            title={t("Orders and Samples")}
            subtitle={t("Your wholesale orders and sample requests")}
            onClick={() => router.push("/dashboard/wholesale")}
          />
          <SettingsRow
            icon={X}
            title={t("buyerLeave")}
            danger
            chevron={false}
            onClick={() => void buyer.leave()}
          />
        </>
      ) : null}
    </div>
  );
}

export function BuyerPane() {
  const t = useT();
  const router = useRouter();
  const buyer = useBuyer();
  const noAccess = useRoleNoAccess(
    t("Buyer accounts are for people aged 18 and over"),
    buyer.profile !== null,
  );
  return (
    <section
      aria-label={t("buyerTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="buyer-pane"
    >
      <PageHeader
        title={t("buyerTitle")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {noAccess ? (
        noAccess
      ) : buyer.state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : buyer.state.status !== "ready" ? (
        <ErrorState
          fill
          title={t("buyerLoadFailedTitle")}
          onRetry={buyer.reload}
        />
      ) : (
        <BuyerForm initial={buyer.profile} />
      )}
    </section>
  );
}
