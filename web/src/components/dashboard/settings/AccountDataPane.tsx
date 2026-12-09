"use client";

// Account and Data (B7): Download My Data, Measurement Vault, Connected
// Accounts and Delete Account. The B4 rights links resolve here.
import { useRouter } from "next/navigation";
import { Ban, Link2, Ruler, Send } from "lucide-react";
import { Banner } from "@/components/ui/Banner";
import { useToasts } from "../toast-context";
import { PaneError, PaneHeader, RowsSkeleton } from "./PaneParts";
import { SectionHead, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";

const METHOD_LABEL = { google: "Google", apple: "Apple", email: "Email" };

export function AccountDataPane() {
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
      showToast({ kind: "success", message: "Export downloaded" });
    } catch {
      showToast({ kind: "error", message: "Export failed, try again" });
    }
  };

  return (
    <section
      aria-label="Account and Data"
      className="flex min-w-0 flex-1 flex-col"
      data-testid="account-pane"
    >
      <PaneHeader
        title="Account and Data"
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {settings.loading ? (
        <RowsSkeleton sections={[3, 1]} />
      ) : settings.error || !account ? (
        <PaneError
          title="Couldn't load your account"
          onRetry={() => void settings.reload()}
        />
      ) : (
        <div className="flex flex-col">
          {account.deletion_state === "deletion_pending" ? (
            <div className="px-4 pb-2">
              <Banner tone="warn">
                Account deletion requested. Your data is removed after 30 days,
                and signing in before then cancels it.
              </Banner>
            </div>
          ) : null}
          <SectionHead>Your Data</SectionHead>
          <SettingsRow
            icon={Send}
            title="Download My Data"
            subtitle="Get a copy of your profile and activity"
            onClick={() => void download()}
            testId="export-data"
          />
          <SettingsRow
            icon={Ruler}
            title="Measurement Vault"
            subtitle="Photos and measurements you saved"
            href="/dashboard/vault"
          />
          <SettingsRow
            icon={Link2}
            title="Connected Accounts"
            subtitle="Apple and Google sign-in"
            value={METHOD_LABEL[account.sign_in_method ?? "google"]}
            chevron={false}
          />
          <SectionHead>Delete</SectionHead>
          <SettingsRow
            icon={Ban}
            title="Delete Account"
            subtitle="Removes your profile after 30 days"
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
