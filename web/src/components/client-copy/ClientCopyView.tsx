"use client";

// The client's page behind the link of their copy: who took the measurements,
// the newest value of each in cm or in, how long the link works, and Stop
// Receiving Copies. An expired or stopped link says so and shows no values.
import { useEffect, useState } from "react";
import { CircleCheck, CircleX, Clock } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Button } from "@/components/ui/Button";
import { Chip } from "@/components/ui/Chip";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { Skeleton } from "@/components/ui/Skeleton";
import { valueText } from "@/components/dashboard/vault/vault-data";
import { consentDate } from "@/components/parent-consent/parent-consent-copy";
import { useClientCopy } from "@/controllers/use-client-copy";
import { useUnits } from "@/controllers/use-units";
import type { ClientCopy } from "@/models/entities/client-book";
import { useT } from "@/i18n/I18nProvider";

/** The page at /client-copy#<token>: the token is read from the fragment, which a browser never sends. */
export function ClientCopyFromLink() {
  const [token, setToken] = useState<string | null | undefined>(undefined);
  useEffect(() => {
    const read = () =>
      setToken(decodeURIComponent(window.location.hash.slice(1)) || null);
    read();
    window.addEventListener("hashchange", read);
    return () => window.removeEventListener("hashchange", read);
  }, []);
  if (token === undefined) return null;
  return <ClientCopyView key={token ?? ""} token={token ?? ""} />;
}

export function ClientCopyView({ token }: { token: string }) {
  const t = useT();
  const { page, stopping, error, stop, reload } = useClientCopy(token);

  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center bg-bg px-5 py-12 sm:justify-center sm:px-6 sm:py-16"
      data-testid="client-copy"
    >
      <div className="flex w-full max-w-lg flex-col gap-8">
        <header className="flex flex-col items-center gap-2 text-center">
          <BrandWordmark className="block h-8 w-auto" />
          <p className="text-caption text-text-2">
            {t("The Fashion Social App by Cuesoft")}
          </p>
        </header>
        <section
          aria-live="polite"
          className="flex flex-col gap-6 rounded-card border border-border bg-bg-elev p-5 sm:p-8"
        >
          {page.kind === "loading" ? (
            <div aria-busy="true" className="flex flex-col gap-4">
              <span className="sr-only">{t("Loading…")}</span>
              <Skeleton className="h-7 w-3/4" />
              <Skeleton className="h-4 w-full" />
              <Skeleton className="h-40 w-full" />
            </div>
          ) : page.kind === "invalid" ? (
            <Notice
              icon={<CircleX size={28} aria-hidden />}
              title={t("This link is not valid")}
              body={t(
                "Open the newest message from Apparule, or ask your designer to send a new copy.",
              )}
            />
          ) : page.kind === "failed" ? (
            <div className="flex flex-col gap-4">
              <Notice
                icon={<CircleX size={28} aria-hidden />}
                title={t("Couldn't load this link")}
                body={t("Check your connection and try again.")}
              />
              <Button kind="secondary" onClick={() => void reload()}>
                {t("Try Again")}
              </Button>
            </div>
          ) : (
            <CopyBody
              copy={page.copy}
              stopping={stopping}
              error={error}
              onStop={() => void stop()}
            />
          )}
        </section>
        <footer className="text-center text-micro text-text-2">
          {t("Apparule is made by Cuesoft.")}{" "}
          <a
            href="https://terms.cuesoft.io/apparule/"
            target="_blank"
            rel="noreferrer"
            className="text-link underline underline-offset-2"
          >
            {t("Terms")}
          </a>{" "}
          {t("and")}{" "}
          <a
            href="https://privacy.cuesoft.io/apparule/"
            target="_blank"
            rel="noreferrer"
            className="text-link underline underline-offset-2"
          >
            {t("Privacy Policy")}
          </a>
          .
        </footer>
      </div>
    </main>
  );
}

function Notice({
  icon,
  title,
  body,
}: {
  icon: React.ReactNode;
  title: string;
  body: string;
}) {
  return (
    <div className="flex flex-col items-center gap-3 text-center">
      <span className="grid size-14 place-items-center rounded-pill bg-raised text-text-2">
        {icon}
      </span>
      <h1 className="text-title font-bold text-text">{title}</h1>
      <p className="text-body text-text-2">{body}</p>
    </div>
  );
}

function CopyBody({
  copy,
  stopping,
  error,
  onStop,
}: {
  copy: ClientCopy;
  stopping: boolean;
  error: string | null;
  onStop: () => void;
}) {
  const t = useT();
  const units = useUnits();
  const designer = copy.designer.display_name || copy.designer.username;
  if (copy.state === "stopped") {
    return (
      <Notice
        icon={<CircleCheck size={28} aria-hidden className="text-success" />}
        title={t("Copies stopped")}
        body={t(
          "You will not get copies like this from any designer to this contact, and this link no longer shows your measurements.",
        )}
      />
    );
  }
  if (copy.state === "expired") {
    return (
      <Notice
        icon={<Clock size={28} aria-hidden />}
        title={t("This link has expired")}
        body={t("Ask {designer} to send you a new copy.", { designer })}
      />
    );
  }
  return (
    <>
      <div className="flex flex-col gap-2">
        <h1 className="text-title-lg font-bold text-text">
          {t("Your Measurements")}
        </h1>
        <p className="text-body text-text-2">
          {t("{designer} took these measurements for you on Apparule.", {
            designer,
          })}
        </p>
      </div>
      <div className="flex flex-col gap-1">
        <div
          role="group"
          aria-label={t("Unit")}
          className="flex gap-1 self-end"
        >
          <Chip
            kind={units.system === "imperial" ? "selected" : "default"}
            onClick={() => units.setSystem("imperial")}
            aria-label={t("Inches")}
            label={t("in")}
          />
          <Chip
            kind={units.system === "metric" ? "selected" : "default"}
            onClick={() => units.setSystem("metric")}
            aria-label={t("Centimetres")}
            label={t("cm")}
          />
        </div>
        <ul data-testid="client-copy-measures">
          {copy.measurements.map((m) => (
            <li
              key={m.name}
              className="flex min-h-[46px] items-center gap-2 border-b border-border px-1 py-3"
            >
              <span className="text-body text-text">
                {humanizeMeasureName(m.name)}
              </span>
              <span className="grow" />
              <span className="text-body tabular-nums text-text-2">
                {valueText(m.value_cm, units.system)}
              </span>
            </li>
          ))}
        </ul>
      </div>
      <p className="text-caption text-text-2">
        {t("This link works until {date}. It needs no account.", {
          date: consentDate(copy.expires_at),
        })}
      </p>
      {error ? <Banner tone="error">{error}</Banner> : null}
      <Button
        kind="secondary"
        className="w-full"
        loading={stopping}
        onClick={onStop}
        data-testid="client-copy-stop"
      >
        {t("Stop Receiving Copies")}
      </Button>
    </>
  );
}
