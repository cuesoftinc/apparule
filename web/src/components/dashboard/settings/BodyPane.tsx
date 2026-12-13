"use client";

// Body (B7, R118): the body the 3D models show, the same choice the body step
// asks after the age step. Measure, Try On and the Vault read the new body at
// once.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { BodyChoiceOptions } from "@/components/body-choice/BodyChoiceOptions";
import { bodyChoiceOf, type BodyChoice } from "@/models/entities/account";
import { Bone } from "@/components/ui/Skeleton";
import { useToasts } from "../toast-context";
import { PANE_FORM } from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

export function BodyPane() {
  const t = useT();
  const { account, loading, error, reload, updateAccount } = useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();
  const [saving, setSaving] = useState(false);

  const choose = async (choice: BodyChoice) => {
    if (saving || !account || bodyChoiceOf(account) === choice) return;
    setSaving(true);
    try {
      await updateAccount({ body_choice: choice });
      showToast({ kind: "success", message: N_("Body saved") });
    } catch {
      showToast({ kind: "error", message: N_("Couldn't save your body") });
    } finally {
      setSaving(false);
    }
  };

  return (
    <section
      aria-label={t("settingsBodyTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="body-pane"
    >
      <PageHeader
        title={t("settingsBodyTitle")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {loading ? (
        <div
          role="status"
          aria-busy="true"
          aria-label={t("Loading")}
          className={clsx(
            "flex flex-col gap-3 px-4 pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
        >
          <div className="flex flex-col">
            {[0, 1].map((i) => (
              <span key={i} className="flex h-[22px] items-center">
                <Bone
                  className={clsx(
                    "h-3.5 rounded-pill",
                    i === 1 ? "w-3/5" : "w-full",
                  )}
                />
              </span>
            ))}
          </div>
          <div className="flex flex-col gap-2">
            {[0, 1, 2].map((i) => (
              <Bone key={i} className="h-[94px] rounded-card" />
            ))}
          </div>
        </div>
      ) : error || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load your body")}
          onRetry={() => void reload()}
        />
      ) : (
        <div
          className={clsx(
            "flex flex-col gap-3 px-4 pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
        >
          <p className="text-body-lg text-text-2">{t("bodyChoiceSubtitle")}</p>
          <BodyChoiceOptions
            selected={bodyChoiceOf(account)}
            onChange={(choice) => void choose(choice)}
            disabled={saving}
          />
        </div>
      )}
    </section>
  );
}
