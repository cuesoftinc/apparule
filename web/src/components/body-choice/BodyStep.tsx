"use client";

// Which Body Should We Show You? on the web (R118): the optional step after
// the age step, before the dashboard. Woman, Man or the unisex body; Skip
// records only that the step was skipped, so no body is chosen and the first
// portrait asks Woman or Man. Settings changes it later.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Button } from "@/components/ui/Button";
import { BodyChoiceOptions } from "./BodyChoiceOptions";
import { clearBodyStepPending } from "@/lib/body-step";
import {
  accountRepo,
  type AccountPatch,
} from "@/models/repositories/account-repo";
import type { BodyChoice } from "@/models/entities/account";
import { useT } from "@/i18n/I18nProvider";

export function BodyStep() {
  const t = useT();
  const { account, replaceAccount } = useAuth();
  const [choice, setChoice] = useState<BodyChoice | null>(null);
  const [busy, setBusy] = useState(false);

  const answer = async (patch: AccountPatch) => {
    if (busy || !account) return;
    setBusy(true);
    try {
      replaceAccount(await accountRepo.updateMe(patch));
    } catch {
      // It can be chosen again in Settings; the step still ends.
    } finally {
      clearBodyStepPending(account.id);
    }
  };
  const save = () => (choice ? answer({ body_choice: choice }) : undefined);
  // Skipping chooses no body: the first portrait asks Woman or Man.
  const skip = () => answer({ body_step_skipped: true });

  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center justify-center bg-bg px-6 py-16"
      data-testid="body-step"
    >
      <div className="flex w-full max-w-md flex-col gap-8">
        <header className="flex flex-col items-center gap-6 text-center">
          <BrandWordmark className="block h-8 w-auto" />
          <div className="flex flex-col gap-2">
            <p className="text-caption font-semibold uppercase tracking-wide text-accent-text">
              {t("bodyChoiceEyebrow")}
            </p>
            <h1 className="text-balance text-title-lg font-bold text-text">
              {t("bodyChoiceHeading")}
            </h1>
            <p className="text-body text-text-2">{t("bodyChoiceSubtitle")}</p>
          </div>
        </header>
        <form
          noValidate
          className="flex flex-col gap-3"
          onSubmit={(event) => {
            event.preventDefault();
            void save();
          }}
        >
          <BodyChoiceOptions
            selected={choice}
            onChange={setChoice}
            disabled={busy}
          />
          <div className="pt-3">
            <ButtonGroup className="flex-col">
              <Button
                type="submit"
                loading={busy}
                disabled={!choice}
                className="w-full"
              >
                {t("bodyChoiceContinue")}
              </Button>
              <Button kind="ghost" disabled={busy} onClick={() => void skip()}>
                {t("bodyChoiceSkip")}
              </Button>
            </ButtonGroup>
          </div>
        </form>
      </div>
    </main>
  );
}
