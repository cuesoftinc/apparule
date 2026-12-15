"use client";

// Branded error boundary — the token-styled counterpart to not-found.tsx
// (system QA: an uncaught render error previously fell through to Next's
// unstyled default). Retry re-renders the segment; the quiet link goes home:
// a signed-in visitor to their feed, anyone else to the landing page.
import { AlertTriangle } from "@/components/icons/first-load";
import { AppHomeLink } from "@/components/auth/AppHomeLink";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Button } from "@/components/ui/Button";
import ReportNextjsError from "@/components/templates/observability/report-nextjs-error";
import { useT } from "@/i18n/I18nProvider";

export default function ErrorPage({
  error,
  reset,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const t = useT();
  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center justify-center gap-4 bg-bg px-6 text-center"
    >
      <ReportNextjsError error={error} />
      <BrandWordmark className="block h-7 w-auto" />
      <span className="grid size-14 place-items-center rounded-pill border border-border text-warn">
        <AlertTriangle size={28} aria-hidden />
      </span>
      <h1 className="text-body-lg font-semibold text-text">
        {t("Something went wrong")}
      </h1>
      <p className="max-w-sm text-body text-text-2">
        {t("An unexpected error interrupted this screen — your data is safe.")}
      </p>
      <div className="flex items-center gap-2">
        <Button kind="primary" onClick={() => reset()}>
          {t("Try Again")}
        </Button>
        <AppHomeLink className="inline-flex h-12 items-center justify-center whitespace-nowrap rounded-card border border-border bg-bg-elev px-4 text-body font-bold text-text transition-[background-color,transform] duration-120 ease-standard hover:bg-hover active:scale-[0.98] active:bg-pressed motion-reduce:transition-none motion-reduce:active:scale-100">
          {t("Back Home")}
        </AppHomeLink>
      </div>
    </main>
  );
}
