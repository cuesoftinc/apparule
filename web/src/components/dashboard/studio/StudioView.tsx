"use client";

// The Designer Studio (R15), as the app's: what a designer makes (looks,
// Reels, Go Live) and runs (earnings, shows and events), each row an
// existing screen. A shopper is offered Become a Designer instead.
import { useRouter } from "next/navigation";
import {
  Calendar,
  PenTool,
  Radio,
  Shirt,
  Sparkles,
  SquarePlay,
  Users,
  Wallet,
} from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { useCapability } from "@/controllers/use-capabilities";
import { useCreators } from "@/components/create/CreatorsProvider";
import { SettingsRow } from "@/components/dashboard/settings/SettingsRow";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import { AppPage, PageBody, PageHeader } from "../page-scaffold";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { SectionHead } from "@/components/ui/SectionHead";

export function StudioView() {
  const t = useT();
  const router = useRouter();
  const { account, status } = useAuth();
  const creators = useCreators();
  const photos = useCapability("uploads_images");
  const reels = useCapability("reels");
  const live = useCapability("live");
  const back = {
    label: N_("Back"),
    onBack: () =>
      router.push(account ? `/dashboard/${account.username}` : "/dashboard"),
  };

  return (
    <AppPage>
      <PageHeader title={t("Designer Studio")} back={back} />
      <PageBody>
        {status === "loading" || !account ? (
          <RowsSkeleton sections={[3, 3]} />
        ) : !account.designer.enabled ? (
          <SettingsRow
            icon={Sparkles}
            title={t("Become a Designer")}
            subtitle={t(
              "Become a designer to post looks, take orders and go live.",
            )}
            href="/dashboard/settings/designer"
          />
        ) : (
          <>
            <SectionHead className="px-page py-3 md:px-0" title={t("Create")} />
            {photos ? (
              <SettingsRow
                icon={Shirt}
                title={t("Post a Look")}
                subtitle={t("Upload photos of a new look")}
                href="/dashboard/create"
              />
            ) : null}
            {photos ? (
              <SettingsRow
                icon={PenTool}
                title={t("Sketch to 3D")}
                subtitle={t("Turn a sketch into a 3D garment for Try On")}
                href="/dashboard/designer/studio"
              />
            ) : null}
            {reels ? (
              <SettingsRow
                icon={SquarePlay}
                title={t("Post a Reel")}
                subtitle={t("Record or upload a short video")}
                onClick={creators.openReel}
              />
            ) : null}
            {live ? (
              <SettingsRow
                icon={Radio}
                title={t("Go Live")}
                subtitle={t("Show a look on a live runway")}
                href="/dashboard/live/go"
              />
            ) : null}
            <SectionHead
              className="px-page py-3 md:px-0"
              title={t("Business")}
            />
            <SettingsRow
              icon={Users}
              title={t("Client Book")}
              subtitle={t("Your clients, their measurements and orders")}
              href="/dashboard/studio/clients"
            />
            <SettingsRow
              icon={Wallet}
              title={t("Earnings & Payouts")}
              subtitle={t("Payouts and what is in escrow")}
              href="/dashboard/earnings"
            />
            <SettingsRow
              icon={Calendar}
              title={t("Shows and Events")}
              subtitle={t("Runways, fashion weeks and events")}
              href="/dashboard/events"
            />
          </>
        )}
      </PageBody>
    </AppPage>
  );
}
