"use client";

// The shop customer's page behind the link that asks for their consent: the
// designer who asks, what for (three purposes), which measurements, what a No
// does, the age step (18 or older answers alone, 13 to 17 through a parent or
// guardian, under 13 can only decline) and Agree or Decline; once agreed,
// Withdraw My Consent. No account is needed. An answered, withdrawn or
// expired link says so and holds no choice.
import { useEffect, useId, useState } from "react";
import { CircleCheck, CircleX, Clock } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Button } from "@/components/ui/Button";
import { EmptyState } from "@/components/ui/EmptyState";
import { humanizeMeasureName } from "@/components/ui/ManualMeasureRow";
import { Skeleton } from "@/components/ui/Skeleton";
import { ChoiceCard, TickRow } from "@/components/parent-consent/ChoiceCard";
import { consentDate } from "@/components/parent-consent/parent-consent-copy";
import {
  useClientConsent,
  type ConsentAnswer as Answer,
} from "@/controllers/use-client-consent";
import type {
  ClientConsentLink,
  ConsentAgeBand,
} from "@/models/entities/client-book";
import { useT } from "@/i18n/I18nProvider";

/** The page at /client-consent#<token>: the token is read from the fragment, which a browser never sends. */
export function ClientConsentFromLink() {
  const [token, setToken] = useState<string | null | undefined>(undefined);
  useEffect(() => {
    const read = () =>
      setToken(decodeURIComponent(window.location.hash.slice(1)) || null);
    read();
    window.addEventListener("hashchange", read);
    return () => window.removeEventListener("hashchange", read);
  }, []);
  if (token === undefined) return null;
  return <ClientConsentView key={token ?? ""} token={token ?? ""} />;
}

export function ClientConsentView({ token }: { token: string }) {
  const t = useT();
  const { page, deciding, error, decide, reload } = useClientConsent(token);

  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center bg-bg px-5 py-12 sm:justify-center sm:px-6 sm:py-16"
      data-testid="client-consent"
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
            <EmptyState
              context="profile"
              as="h1"
              tone="neutral"
              icon={CircleX}
              title={t("This link is not valid")}
              line={t(
                "Open the newest message from Apparule, or ask your designer to send a new request.",
              )}
            />
          ) : page.kind === "failed" ? (
            <div className="flex flex-col gap-4">
              <EmptyState
                context="profile"
                as="h1"
                tone="neutral"
                icon={CircleX}
                title={t("Couldn't load this link")}
                line={t("Check your connection and try again.")}
              />
              <Button kind="secondary" onClick={() => void reload()}>
                {t("Try Again")}
              </Button>
            </div>
          ) : (
            <LinkBody
              link={page.link}
              deciding={deciding}
              error={error}
              onAnswer={(answer) => void decide(answer, page.link.text_version)}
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

function LinkBody({
  link,
  deciding,
  error,
  onAnswer,
}: {
  link: ClientConsentLink;
  deciding: Answer["decision"] | null;
  error: string | null;
  onAnswer: (answer: Answer) => void;
}) {
  const t = useT();
  const designer = link.designer.display_name || link.designer.username;
  if (link.state === "expired") {
    return (
      <EmptyState
        context="profile"
        as="h1"
        tone="neutral"
        icon={Clock}
        title={t("This link is no longer active")}
        line={
          designer
            ? t("Ask {designer} to send you a new one.", { designer })
            : t("Ask the shop to send you a new one.")
        }
      />
    );
  }
  if (link.state === "replaced") {
    const withdrawn = Boolean(link.withdrawn_at);
    return (
      <div className="flex flex-col gap-6">
        <EmptyState
          context="profile"
          as="h1"
          tone={withdrawn ? "success" : "neutral"}
          icon={withdrawn ? CircleCheck : Clock}
          title={
            withdrawn
              ? t("You withdrew this agreement")
              : t("This agreement was replaced by a newer one")
          }
          line={
            withdrawn
              ? t(
                  "The shop has been told. Anything recorded under this agreement was removed.",
                )
              : t(
                  "You can still withdraw it here. Anything recorded under it is then removed.",
                )
          }
        />
        {withdrawn ? null : (
          <>
            {error ? <Banner tone="error">{error}</Banner> : null}
            <Button
              kind="secondary"
              className="w-full"
              loading={deciding === "withdraw"}
              disabled={deciding !== null}
              onClick={() => onAnswer({ decision: "withdraw" })}
              data-testid="consent-withdraw"
            >
              {t("Withdraw My Consent")}
            </Button>
          </>
        )}
      </div>
    );
  }
  if (link.state === "declined") {
    return (
      <EmptyState
        context="profile"
        as="h1"
        tone="neutral"
        icon={CircleX}
        title={t("You declined")}
        line={t(
          "{designer} keeps nothing about you and has been told. They cannot ask again for a week.",
          { designer },
        )}
      />
    );
  }
  if (link.state === "withdrawn") {
    return (
      <EmptyState
        context="profile"
        as="h1"
        tone="success"
        icon={CircleCheck}
        title={t("You withdrew your consent")}
        line={
          designer
            ? t(
                "{designer} deleted every measurement, photo and copy held for you and has been told.",
                { designer },
              )
            : t(
                "The shop deleted every measurement, photo and copy held for you and has been told.",
              )
        }
      />
    );
  }
  if (link.state === "granted") {
    return (
      <div className="flex flex-col gap-6">
        <EmptyState
          context="profile"
          as="h1"
          tone="success"
          icon={CircleCheck}
          title={t("You agreed")}
          line={
            designer
              ? t(
                  "{designer} can keep and use the measurements listed. You can withdraw your consent here at any time; everything held for you is then deleted.",
                  { designer },
                )
              : t(
                  "The shop can keep and use the measurements you agreed to. You can withdraw your consent here at any time; everything held for you is then deleted.",
                )
          }
        />
        <Measures link={link} />
        {error ? <Banner tone="error">{error}</Banner> : null}
        <Button
          kind="secondary"
          className="w-full"
          loading={deciding === "withdraw"}
          disabled={deciding !== null}
          onClick={() => onAnswer({ decision: "withdraw" })}
          data-testid="consent-withdraw"
        >
          {t("Withdraw My Consent")}
        </Button>
      </div>
    );
  }
  return (
    <OpenBody
      link={link}
      designer={designer}
      deciding={deciding}
      error={error}
      onAnswer={onAnswer}
    />
  );
}

function Measures({ link }: { link: ClientConsentLink }) {
  const t = useT();
  return (
    <div className="flex flex-col gap-2">
      <h2 className="text-body font-semibold text-text">
        {t("Which measurements")}
      </h2>
      <ul
        data-testid="client-consent-measures"
        className="flex flex-wrap gap-2"
      >
        {link.measures.map((name) => (
          <li
            key={name}
            className="rounded-pill border border-border bg-bg px-3 py-1 text-caption text-text"
          >
            {humanizeMeasureName(name)}
          </li>
        ))}
      </ul>
      <p className="text-caption text-text-2">
        {t(
          "Only the body measurements listed here. Nothing else about you is kept.",
        )}
      </p>
    </div>
  );
}

function OpenBody({
  link,
  designer,
  deciding,
  error,
  onAnswer,
}: {
  link: ClientConsentLink;
  designer: string;
  deciding: Answer["decision"] | null;
  error: string | null;
  onAnswer: (answer: Answer) => void;
}) {
  const t = useT();
  const [band, setBand] = useState<ConsentAgeBand | null>(null);
  const [parent, setParent] = useState(false);
  const ageId = useId();
  const busy = deciding !== null;
  const teen = band === "13_17";
  const canAnswer = band !== null && (!teen || parent);
  const purposes: Record<ClientConsentLink["purposes"][number], string> = {
    keep: t("Keep the measurements they take for you in their client book."),
    make: t("Use them to make and fit your garments."),
    copy: t("Send you a copy of your measurements."),
  };
  const answer = (decision: "agree" | "decline") => {
    if (!band || busy) return;
    onAnswer({ decision, ageBand: band, byParent: teen });
  };

  return (
    <>
      <div className="flex flex-col gap-2">
        <h1 className="text-title-lg font-bold text-text">
          {t("{designer} asks to keep your measurements", { designer })}
        </h1>
        <p className="text-body text-text-2">
          {t(
            "Apparule, made by Cuesoft, asks you itself rather than relying on the shop’s word. Read what {designer} (@{username}) would keep and why, then agree or decline. You do not need an account.",
            { designer, username: link.designer.username },
          )}
        </p>
      </div>
      <div className="flex flex-col gap-2">
        <h2 className="text-body font-semibold text-text">{t("What for")}</h2>
        <ul className="flex list-disc flex-col gap-1 ps-5 text-body text-text-2">
          {link.purposes.map((p) => (
            <li key={p}>{purposes[p]}</li>
          ))}
        </ul>
      </div>
      <Measures link={link} />
      <div className="flex flex-col gap-2">
        <h2 className="text-body font-semibold text-text">
          {t("If you decline or withdraw later")}
        </h2>
        <p className="text-body text-text-2">
          {t(
            "{designer} deletes every measurement, photo and copy held for you. You can withdraw any time from this same link.",
            { designer },
          )}
        </p>
      </div>
      <div
        role="radiogroup"
        aria-labelledby={ageId}
        className="flex flex-col gap-2"
      >
        <h2 id={ageId} className="text-body font-semibold text-text">
          {t("How old are you?")}
        </h2>
        <ChoiceCard
          title={t("18 or older")}
          detail={t("You answer for yourself.")}
          selected={band === "18_plus"}
          onSelect={() => setBand("18_plus")}
        />
        <ChoiceCard
          title={t("13 to 17")}
          detail={t("A parent or guardian must answer.")}
          selected={band === "13_17"}
          onSelect={() => setBand("13_17")}
        />
        <ChoiceCard
          title={t("Under 13")}
          detail={t("Apparule cannot keep measurements for you.")}
          selected={band === "under_13"}
          onSelect={() => setBand("under_13")}
        />
      </div>
      {teen ? (
        <TickRow
          label={t("I am this customer’s parent or guardian")}
          checked={parent}
          onChange={setParent}
        />
      ) : null}
      {band === "under_13" ? (
        <Banner tone="info">
          {t(
            "Apparule does not keep measurements for anyone under 13, so you can only decline.",
          )}
        </Banner>
      ) : null}
      <p className="text-caption text-text-2">
        {t("This link works until {date}. It needs no account.", {
          date: consentDate(link.expires_at),
        })}
      </p>
      {error ? <Banner tone="error">{error}</Banner> : null}
      <div className="grid grid-cols-2 gap-4">
        <Button
          kind="secondary"
          loading={deciding === "decline"}
          disabled={!canAnswer || busy}
          onClick={() => answer("decline")}
          data-testid="consent-decline"
        >
          {t("Decline")}
        </Button>
        <Button
          kind="primary"
          loading={deciding === "agree"}
          disabled={!canAnswer || busy || band === "under_13"}
          onClick={() => answer("agree")}
          data-testid="consent-agree"
        >
          {t("Agree")}
        </Button>
      </div>
    </>
  );
}
