import type { Metadata } from "next";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { Suspense } from "react";
import { SignInGate } from "@/auth/SignInGate";
import { SignInFailureNotice } from "@/auth/SignInFailureNotice";
import { AuthFrame } from "@/components/auth/AuthFrame";
import { SignInMethods } from "@/components/auth/SignInMethods";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { pageMetadata } from "@/data/seo";
import { safeReturnPath } from "@/lib/return-path";
import { signInHostRedirect } from "@/lib/sign-in-host";
import { signInProviders } from "@/lib/sign-in-providers";
import { PRIVACY_NOTICE_URL, TERMS_URL } from "@/lib/support";
import { getT } from "@/i18n/server";

// Single auth screen per flows/auth.md §5 — Google, Apple and one field for an
// email or a phone number with one Continue button (R115), plus legal links (X-1: no username/password anywhere, product-wide). SignInGate is the
// flows/auth.md §2 reverse guard: a signed-in visitor is replaced to
// /dashboard and never sees this screen. Apple's button shows only when the
// API reports Sign in with Apple as configured (a deployment without Apple
// keys shows Google and email, never a dead button). Apple comes first, as the
// Figma Welcome masters and the phone app order it. AuthFrame lays the page
// out for each width (the photograph beside or above the form on tablet and
// desktop, the phone column under 744).
const LEGAL_LINK =
  "rounded-sm text-link underline underline-offset-2 transition-colors duration-120 ease-standard hover:text-text active:opacity-70 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none";

export function generateMetadata(): Metadata {
  return {
    ...pageMetadata(
      "/signin",
      "Sign in — Apparule",
      "Sign in to Apparule with Google, Apple or an emailed code",
    ),
    // A sign-in form is no search result (src/lib/seo-routes.json: private).
    robots: { index: false, follow: false },
  };
}

export default async function SignInPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const t = await getT();
  const query = await searchParams;
  const params = new URLSearchParams();
  for (const key of ["error", "error_description", "message"]) {
    const value = query[key];
    if (typeof value === "string") params.set(key, value);
  }
  const failureQuery = params.toString();
  // ?redirectTo= is where sign-in lands (the public deletion page sends its
  // visitors to the Delete Account pane); only a same-site path is followed.
  // ?next= is the same, as an ended session sends it.
  const redirectTo = safeReturnPath(query.redirectTo ?? query.next);
  const providers = signInProviders();
  // sign-in starts only on the host that owns the provider callback
  const requestHeaders = await headers();
  const moveTo = signInHostRedirect({
    callbackOrigin: (await providers).callbackOrigin,
    requestHost:
      requestHeaders.get("x-forwarded-host") ?? requestHeaders.get("host"),
    query,
  });
  if (moveTo) redirect(moveTo);
  return (
    <AuthFrame>
      <SignInGate redirectTo={redirectTo}>
        <div className="flex w-full flex-col items-stretch gap-8">
          <header className="flex flex-col items-center gap-2 text-center">
            <h1>
              <span className="sr-only">{t("Sign In")}</span>
              <span aria-hidden="true">
                <BrandWordmark className="block h-10 w-auto" />
              </span>
            </h1>
            <p className="text-body text-text-2">
              {t("Precision measurement meets social fashion")}
            </p>
          </header>

          <SignInFailureNotice query={failureQuery} />

          <Suspense fallback={null}>
            <SignInMethods providers={providers} redirectTo={redirectTo} />
          </Suspense>

          {/* Inline links in a text block carry a persistent underline —
            color alone can't distinguish them (WCAG 1.4.1; axe
            link-in-text-block, 2026-07-21 audit). */}
          <footer className="text-center text-micro text-text-2">
            {t("By continuing you agree to our")}{" "}
            <a
              href={TERMS_URL}
              target="_blank"
              rel="noreferrer"
              className={LEGAL_LINK}
            >
              {t("Terms")}
            </a>{" "}
            {t("and")}{" "}
            <a
              href={PRIVACY_NOTICE_URL}
              target="_blank"
              rel="noreferrer"
              className={LEGAL_LINK}
            >
              {t("Privacy Policy")}
            </a>
            .
          </footer>
        </div>
      </SignInGate>
    </AuthFrame>
  );
}
