"use client";

// Branded 404 — before this the router fell through to Next's default
// error shell (system QA finding: off-brand, no tokens, no way home).
// Same anatomy as the EmptyState masters: icon · one-line · one CTA; the CTA
// takes a signed-in visitor back to the feed, anyone else to the landing.
import { Compass } from "@/components/icons/first-load";
import { AppHomeLink } from "@/components/auth/AppHomeLink";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { useT } from "@/i18n/I18nProvider";

export function NotFoundView() {
  const t = useT();
  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center justify-center gap-4 bg-bg px-6 text-center"
    >
      <BrandWordmark className="block h-7 w-auto" />
      <span className="grid size-14 place-items-center rounded-pill border border-border text-text-2">
        <Compass size={28} aria-hidden />
      </span>
      <h1 className="text-body-lg font-semibold text-text">
        {t("This page doesn't exist")}
      </h1>
      <p className="max-w-sm text-body text-text-2">
        {t("The link may be old, or the outfit may have been taken down.")}
      </p>
      <AppHomeLink className="inline-flex h-12 items-center justify-center whitespace-nowrap rounded-card bg-accent px-4 text-body font-bold text-on-accent transition-[background-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:scale-[0.98] active:bg-accent-pressed motion-reduce:transition-none motion-reduce:active:scale-100">
        {t("Back to Apparule")}
      </AppHomeLink>
    </main>
  );
}
