"use client";

// Replaces the root layout when it throws, so it carries its own <html> and the
// global stylesheet, and no provider: copy here is provider-less, the
// translation context does not exist at this level, so useT answers in English.
import "./globals.css";
import ReportNextjsError from "@/components/templates/observability/report-nextjs-error";
import { ButtonLink } from "@/components/ui/Button";
import { useT } from "@/i18n/I18nProvider";

export default function GlobalError({
  error,
}: {
  error: Error & { digest?: string };
  reset: () => void;
}) {
  const t = useT();
  return (
    <html lang="en">
      <body className="min-h-full bg-bg text-text">
        <ReportNextjsError error={error} />
        <main
          id="main"
          tabIndex={-1}
          className="flex min-h-screen flex-col items-center justify-center gap-4 px-6 text-center"
        >
          <h1 className="text-body-lg font-semibold">
            {t("Something went wrong")}
          </h1>
          <p className="max-w-sm text-body text-text-2">
            {t(
              "An unexpected error interrupted this screen — your data is safe.",
            )}
          </p>
          <ButtonLink href="/" kind="secondary">
            {t("Back Home")}
          </ButtonLink>
        </main>
      </body>
    </html>
  );
}
