import type { Metadata } from "next";
import { SignInGate } from "@/auth/SignInGate";
import { SignInFailureNotice } from "@/auth/SignInFailureNotice";
import { AppleAuthButton } from "@/components/ui/AppleAuthButton";
import { EmailCodeForm } from "@/components/ui/EmailCodeForm";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { GoogleAuthButton } from "@/components/ui/GoogleAuthButton";
import { pageMetadata } from "@/data/seo";
import { safeReturnPath } from "@/lib/return-path";
import { signInProviders } from "@/lib/sign-in-providers";
import { PRIVACY_NOTICE_URL, TERMS_URL } from "@/lib/support";

// Single auth screen per flows/auth.md §5 — Google, Apple and an emailed code,
// plus legal links (X-1: no username/password anywhere, product-wide). SignInGate is the
// flows/auth.md §2 reverse guard: a signed-in visitor is replaced to
// /dashboard and never sees this screen. Apple's button shows only when the
// API reports Sign in with Apple as configured (a deployment without Apple
// keys shows Google and email, never a dead button).
export function generateMetadata(): Metadata {
  return pageMetadata(
    "/signin",
    "Sign in — Apparule",
    "Sign in to Apparule with Google, Apple or an emailed code",
  );
}

export default async function SignInPage({
  searchParams,
}: {
  searchParams: Promise<Record<string, string | string[] | undefined>>;
}) {
  const query = await searchParams;
  const params = new URLSearchParams();
  for (const key of ["error", "error_description", "message"]) {
    const value = query[key];
    if (typeof value === "string") params.set(key, value);
  }
  const failureQuery = params.toString();
  // ?redirectTo= is where sign-in lands (the public deletion page sends its
  // visitors to the Delete Account pane); only a same-site path is followed.
  const redirectTo = safeReturnPath(query.redirectTo);
  const providers = await signInProviders();
  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex flex-1 flex-col items-center justify-center px-6 py-16"
    >
      <SignInGate redirectTo={redirectTo}>
        <div className="flex w-full max-w-sm flex-col items-stretch gap-8">
          <header className="flex flex-col items-center gap-2 text-center">
            <h1>
              <BrandWordmark className="block h-10 w-auto" />
            </h1>
            <p className="text-body text-text-2">
              Precision measurement meets social fashion
            </p>
          </header>

          <SignInFailureNotice query={failureQuery} />

          <div className="flex flex-col items-stretch gap-3">
            <GoogleAuthButton redirectTo={redirectTo} />
            {providers.apple ? (
              <AppleAuthButton redirectTo={redirectTo} />
            ) : null}
          </div>

          <div
            role="separator"
            className="flex items-center gap-3 text-micro text-text-2"
          >
            <span className="h-px flex-1 bg-border" />
            or
            <span className="h-px flex-1 bg-border" />
          </div>

          <EmailCodeForm redirectTo={redirectTo} />

          {/* Inline links in a text block carry a persistent underline —
            color alone can't distinguish them (WCAG 1.4.1; axe
            link-in-text-block, 2026-07-21 audit). */}
          <footer className="text-center text-micro text-text-2">
            By continuing you agree to our{" "}
            <a
              href={TERMS_URL}
              target="_blank"
              rel="noreferrer"
              className="text-link underline underline-offset-2"
            >
              Terms
            </a>{" "}
            and{" "}
            <a
              href={PRIVACY_NOTICE_URL}
              target="_blank"
              rel="noreferrer"
              className="text-link underline underline-offset-2"
            >
              Privacy Policy
            </a>
            .
          </footer>
        </div>
      </SignInGate>
    </main>
  );
}
