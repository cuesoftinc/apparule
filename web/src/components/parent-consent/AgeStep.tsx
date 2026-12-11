"use client";

// Age and Parent Consent on the web (the app's Figma iOS 68:810, Android
// 69:853): the last step of a first sign-in, before the dashboard. 18 or older
// agrees to the terms alone; 13 to 17 gives a parent or guardian's address and
// ticks that they were asked, and the API emails them a link to approve the
// account (the 6 Nov ruling). Leaving signs out, as on the phone.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { useId, useState } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { markBodyStepPending } from "@/lib/body-step";
import { useAgeStep } from "@/controllers/use-parent-consent";
import { ChoiceCard, TickRow } from "./ChoiceCard";
import { useT } from "@/i18n/I18nProvider";

const EMAIL_SHAPE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

export function AgeStep() {
  const t = useT();
  const router = useRouter();
  const { refreshAccount, signOut } = useAuth();
  const [band, setBand] = useState<"13_17" | "18_plus" | null>(null);
  const [email, setEmail] = useState("");
  const [asked, setAsked] = useState(false);
  const [formatError, setFormatError] = useState<string | null>(null);
  const step = useAgeStep(async (answered) => {
    // An adult account is asked which body to show next (R118).
    if (answered.age_band === "18_plus") markBodyStepPending(answered.id);
    await refreshAccount();
  });
  const emailId = useId();
  const helperId = useId();
  const teen = band === "13_17";
  const address = email.trim();
  const canSubmit = band === "18_plus" || (teen && address.length > 0 && asked);

  const submit = () => {
    if (!band || step.busy) return;
    if (teen && (address.length > 254 || !EMAIL_SHAPE.test(address))) {
      setFormatError("Enter a valid email address.");
      return;
    }
    setFormatError(null);
    void step.submit(band, teen ? address : undefined);
  };

  const fieldError = (teen && (formatError ?? step.fieldError)) || undefined;

  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center justify-center bg-bg px-6 py-16"
      data-testid="age-step"
    >
      <div className="flex w-full max-w-md flex-col gap-8">
        <header className="flex flex-col items-center gap-6 text-center">
          <BrandWordmark className="block h-8 w-auto" />
          <div className="flex flex-col gap-2">
            <p className="text-caption font-semibold uppercase tracking-wide text-accent-text">
              {t("Your Age")}
            </p>
            <h1 className="text-title-lg font-bold text-text">
              {t("How Old Are You?")}
            </h1>
            <p className="text-body text-text-2">
              {t(
                "Apparule is for people 13 and over. Under 18s need a parent or guardian to agree.",
              )}
            </p>
          </div>
        </header>

        <form
          noValidate
          className="flex flex-col gap-3"
          onSubmit={(event) => {
            event.preventDefault();
            if (canSubmit) submit();
          }}
        >
          <div
            role="radiogroup"
            aria-label={t("Your Age")}
            className="flex flex-col gap-2"
          >
            <ChoiceCard
              title={t("I am 18 or older")}
              detail={t("You agree to the terms for yourself.")}
              selected={band === "18_plus"}
              onSelect={() => {
                setBand("18_plus");
                setFormatError(null);
                step.clearError();
              }}
            />
            <ChoiceCard
              title={t("I am 13 to 17")}
              detail={t(
                "A parent or guardian must agree before you can use Apparule.",
              )}
              selected={teen}
              onSelect={() => setBand("13_17")}
            />
          </div>

          {teen ? (
            <div className="flex flex-col gap-3 pt-2">
              <div className="flex flex-col gap-2">
                <label
                  htmlFor={emailId}
                  className="text-body font-semibold text-text"
                >
                  {t("Parent or Guardian Email")}
                </label>
                <Input
                  id={emailId}
                  type="email"
                  inputMode="email"
                  autoComplete="email"
                  placeholder={t("parent@example.com")}
                  value={email}
                  aria-describedby={fieldError ? undefined : helperId}
                  error={fieldError}
                  onChange={(event) => {
                    setEmail(event.target.value);
                    setFormatError(null);
                    step.clearError();
                  }}
                />
                {fieldError ? null : (
                  <p id={helperId} className="text-caption text-text-2">
                    {t("We will email them a link to approve you.")}
                  </p>
                )}
              </div>
              <TickRow
                label={t("I have asked my parent or guardian")}
                checked={asked}
                onChange={setAsked}
              />
            </div>
          ) : null}

          {step.formError ? (
            <p role="alert" className="text-caption text-error">
              {step.formError}
            </p>
          ) : null}

          <div className="flex flex-col gap-2 pt-3">
            <ButtonGroup fill>
              <Button type="submit" loading={step.busy} disabled={!canSubmit}>
                {teen ? t("Send Consent Request") : t("Continue")}
              </Button>
              <Button
                kind="ghost"
                onClick={() => {
                  void signOut().then(() => router.replace("/signin"));
                }}
              >
                {t("Back")}
              </Button>
            </ButtonGroup>
          </div>
        </form>
      </div>
    </main>
  );
}
