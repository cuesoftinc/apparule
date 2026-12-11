"use client";

// The sign-in methods under the heading: Apple (only where the API has it), Google and the email or phone code form.
// The page hands over the providers answer as a promise, so the page's HTML streams without waiting on the API.
import { use } from "react";
import { AppleAuthButton } from "@/components/ui/AppleAuthButton";
import { GoogleAuthButton } from "@/components/ui/GoogleAuthButton";
import { IdentifierCodeForm } from "@/components/ui/IdentifierCodeForm";
import type { SignInProviders } from "@/lib/sign-in-providers";
import { useT } from "@/i18n/I18nProvider";

export function SignInMethods({
  providers,
  redirectTo,
}: {
  providers: Promise<SignInProviders>;
  redirectTo?: string;
}) {
  const t = useT();
  const available = use(providers);
  return (
    <>
      <div className="flex flex-col items-stretch gap-3">
        {available.apple ? <AppleAuthButton redirectTo={redirectTo} /> : null}
        <GoogleAuthButton redirectTo={redirectTo} />
      </div>

      <div
        role="separator"
        className="flex items-center gap-3 text-micro text-text-2"
      >
        <span className="h-px flex-1 bg-border" />
        {t("or")}
        <span className="h-px flex-1 bg-border" />
      </div>

      <IdentifierCodeForm
        redirectTo={redirectTo}
        phoneEnabled={available.phone}
      />
    </>
  );
}
