"use client";

// The parent or guardian's page behind the emailed link: it names Apparule and
// Cuesoft, who asked, what approving lets them do and what they can do until
// then, with Approve and Decline. The link answers once; a used, expired or
// replaced link says so and offers no buttons, except that the link that
// approved can withdraw that approval at any time.
import { useEffect, useState } from "react";
import { CircleCheck, CircleX, Clock, ShieldCheck } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { Button } from "@/components/ui/Button";
import { Skeleton } from "@/components/ui/Skeleton";
import { useParentConsentLink } from "@/controllers/use-parent-consent";
import type { ConsentDecision, ParentConsentLink } from "@/models";
import { consentDate as longDate } from "./parent-consent-copy";
import { useT } from "@/i18n/I18nProvider";

/**
 * The page at /parent-consent#<token>: the token is read from the fragment,
 * which a browser never sends, so no server log holds it.
 */
export function ParentConsentFromLink() {
  const [token, setToken] = useState<string | null | undefined>(undefined);
  useEffect(() => {
    const read = () =>
      setToken(decodeURIComponent(window.location.hash.slice(1)) || null);
    read();
    window.addEventListener("hashchange", read);
    return () => window.removeEventListener("hashchange", read);
  }, []);
  if (token === undefined) return null;
  return <ParentConsentView key={token ?? ""} token={token ?? ""} />;
}

export function ParentConsentView({ token }: { token: string }) {
  const t = useT();
  const { page, deciding, error, decide, reload } = useParentConsentLink(token);

  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center bg-bg px-5 py-12 sm:justify-center sm:px-6 sm:py-16"
      data-testid="parent-consent"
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
              <Skeleton className="h-4 w-5/6" />
              <Skeleton className="h-24 w-full" />
            </div>
          ) : page.kind === "invalid" ? (
            <Notice
              icon={<CircleX size={28} aria-hidden />}
              title={t("This link is not valid")}
              body={t(
                "Open the newest email from Apparule, or ask the person who gave your address to send a new link from Parent Approval in the app.",
              )}
            />
          ) : page.kind === "self" ? (
            <Notice
              icon={<ShieldCheck size={28} aria-hidden />}
              title={t("Only your parent or guardian can answer this")}
              body={t(
                "This browser is signed in to the account this link is about. If you are their parent or guardian, sign them out of Apparule on this device, or open the link from your own email on another device.",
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
            <LinkBody
              link={page.link}
              deciding={deciding}
              error={error}
              onDecide={(d) => void decide(d)}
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

function LinkBody({
  link,
  deciding,
  error,
  onDecide,
}: {
  link: ParentConsentLink;
  deciding: ConsentDecision | null;
  error: string | null;
  onDecide: (decision: ConsentDecision) => void;
}) {
  const t = useT();
  const name = link.child.display_name || link.child.username;
  const who = `${name} (@${link.child.username})`;
  if (link.state === "approved") {
    return (
      <div className="flex flex-col gap-6">
        <Notice
          icon={<CircleCheck size={28} aria-hidden className="text-success" />}
          title={t("You approved {name}'s account", { name: name })}
          body={t(
            "{name} can now post, message, measure and order on Apparule. You can withdraw your approval here at any time; they then cannot use Apparule until they ask you again and you approve.",
            { name: name },
          )}
        />
        {error ? (
          <p role="alert" className="text-caption text-error">
            {error}
          </p>
        ) : null}
        <Button
          kind="secondary"
          className="w-full"
          loading={deciding === "withdraw"}
          disabled={deciding !== null}
          onClick={() => onDecide("withdraw")}
          data-testid="consent-withdraw"
        >
          {t("Withdraw Approval")}
        </Button>
      </div>
    );
  }
  if (link.state === "declined") {
    return (
      <Notice
        icon={<CircleX size={28} aria-hidden />}
        title={t("You declined {name}'s account", { name: name })}
        body={t(
          "{name} cannot use Apparule. They can ask you again from Parent Approval in the app; only you can be asked.",
          { name: name },
        )}
      />
    );
  }
  if (link.state === "expired") {
    return (
      <Notice
        icon={<Clock size={28} aria-hidden />}
        title={t("This link has expired")}
        body={t(
          "Ask {name} to send you a new one from Parent Approval in the app.",
          { name: name },
        )}
      />
    );
  }
  if (link.state === "replaced") {
    return (
      <Notice
        icon={<Clock size={28} aria-hidden />}
        title={t("A newer link was sent")}
        body={t(
          "Use the newest email from Apparule. This link no longer approves anything.",
        )}
      />
    );
  }
  return (
    <>
      <div className="flex flex-col gap-2">
        <p className="text-caption font-semibold uppercase tracking-wide text-accent-text">
          {t("Parent or Guardian Approval")}
        </p>
        <h1 className="text-title-lg font-bold text-text">
          {name} {t("asked to use Apparule")}
        </h1>
        <p className="text-body text-text-2">
          {who}{" "}
          {t(
            "is 13 to 17 and gave your email as their parent or guardian when they joined Apparule, the fashion social app by Cuesoft.",
          )}
        </p>
      </div>
      <div className="flex flex-col gap-3">
        <h2 className="text-body font-semibold text-text">
          {t("If you approve, they can:")}
        </h2>
        <ul className="flex flex-col gap-2">
          {link.allows.map((item) => (
            <li
              key={item}
              className="flex items-start gap-2 text-body text-text"
            >
              <CircleCheck
                size={18}
                aria-hidden
                className="mt-px shrink-0 text-accent-text"
              />
              {item}
            </li>
          ))}
        </ul>
        <Banner tone="info">
          {t(
            "Until you approve, they cannot use Apparule, and nothing of theirs is shown to anyone. Accounts under 18 never see ads, and their stories go to followers only.",
          )}
        </Banner>
      </div>
      {error ? (
        <p role="alert" className="text-caption text-error">
          {error}
        </p>
      ) : null}
      <div className="flex flex-col gap-2 sm:flex-row-reverse">
        <Button
          className="w-full sm:flex-1"
          loading={deciding === "approve"}
          disabled={deciding !== null}
          onClick={() => onDecide("approve")}
          data-testid="consent-approve"
        >
          {t("Approve")}
        </Button>
        <Button
          kind="secondary"
          className="w-full sm:flex-1"
          loading={deciding === "decline"}
          disabled={deciding !== null}
          onClick={() => onDecide("decline")}
          data-testid="consent-decline"
        >
          {t("Decline")}
        </Button>
      </div>
      <p className="text-caption text-text-2">
        {t("You can answer once, and this link expires on")}{" "}
        {longDate(link.expires_at)}
        {t(
          ". If you approve, you can withdraw your approval from this link at any time. If you do not know",
        )}{" "}
        {name}
        {t(", decline.")}
      </p>
    </>
  );
}
