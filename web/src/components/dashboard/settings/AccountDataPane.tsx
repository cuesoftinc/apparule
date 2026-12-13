"use client";

// Account and Data (B7): Download My Data, Measurement Vault, Connected
// Accounts and Delete Account. The B4 rights links resolve here.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useRouter } from "next/navigation";
import { Ban, Link2, Ruler, Send } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { useToasts } from "../toast-context";
import { RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

const METHOD_LABEL = { google: "Google", apple: "Apple", email: "Email" };

export function AccountDataPane() {
  const t = useT();
  const settings = useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();
  const { account } = settings;

  const download = async () => {
    try {
      const url = await settings.exportData();
      const anchor = document.createElement("a");
      anchor.href = url;
      anchor.download = "apparule-export.json";
      anchor.click();
      URL.revokeObjectURL(url);
      showToast({ kind: "success", message: N_("Export downloaded") });
    } catch {
      showToast({ kind: "error", message: N_("Export failed, try again") });
    }
  };

  return (
    <section
      aria-label={t("Account and Data")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="account-pane"
    >
      <PageHeader
        title={t("Account and Data")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {settings.loading ? (
        <RowsSkeleton sections={[3, 1]} />
      ) : settings.error || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load your account")}
          onRetry={() => void settings.reload()}
        />
      ) : (
        <div className="flex flex-col">
          {account.deletion_state === "deletion_pending" ? (
            <div className="px-page pb-2">
              <Banner tone="warn">
                {t(
                  "Account deletion requested. Your data is removed after 30 days, and signing in before then cancels it.",
                )}
              </Banner>
            </div>
          ) : null}
          <GroupTitle>{t("Your Data")}</GroupTitle>
          <SettingsRow
            icon={Send}
            title={t("Download My Data")}
            subtitle={t("Get a copy of your profile and activity")}
            onClick={() => void download()}
            testId="export-data"
          />
          <SettingsRow
            icon={Ruler}
            title={t("Measurement Vault")}
            subtitle={t("Photos and measurements you saved")}
            href="/dashboard/vault"
          />
          <SettingsRow
            icon={Link2}
            title={t("Connected Accounts")}
            subtitle={t("Apple and Google sign-in")}
            value={METHOD_LABEL[account.sign_in_method ?? "google"]}
            chevron={false}
          />
          <GroupTitle>{t("Delete")}</GroupTitle>
          <SettingsRow
            icon={Ban}
            title={t("Delete Account")}
            subtitle={t("Removes your profile after 30 days")}
            href="/dashboard/settings/account/delete"
            danger
            disabled={account.deletion_state === "deletion_pending"}
            testId="delete-all"
          />
        </div>
      )}
    </section>
  );
}
