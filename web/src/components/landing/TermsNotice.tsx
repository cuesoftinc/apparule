"use client";

import { useState, useSyncExternalStore } from "react";
import clsx from "clsx";
import { IconButton } from "@/components/ui/IconButton";
import { useT } from "@/i18n/I18nProvider";
import { CloseGlyph } from "./NavMenu";
import { Container } from "./parts";

const TERMS_URL = "https://terms.cuesoft.io/apparule/";
const CLOSED_KEY = "apparule.terms-2027-01-25";
/** 25 January 2027, 00:00 in Lagos: the terms apply and the notice ends. */
const ENDS = Date.UTC(2027, 0, 24, 23);

// Runs before the notice is painted, so a visitor who closed it (or comes
// after the day) never sees it flash by.
const hideScript = [
  `(function(){try{if(Date.now()>=${ENDS}`,
  `localStorage.getItem("${CLOSED_KEY}"))document.documentElement.setAttribute("data-terms-notice","off");}catch(e){}})();`,
].join("||");

// The same two facts for a visitor who comes from another page of the site:
// React puts the script in there without running it.
const never = () => () => {};
function isOver() {
  try {
    return Date.now() >= ENDS || localStorage.getItem(CLOSED_KEY) !== null;
  } catch {
    return false;
  }
}

// The notice that the Apparule terms change, on the public pages until the
// day. Wide screens show all of it; a phone shows the first sentence and opens
// the rest, with the browser's own control so it opens without JavaScript.
// `underNav` leaves room for the home page's fixed nav, and lies over the room
// the hero leaves for it, so there is one gap and not two.
export function TermsNotice({ underNav = false }: { underNav?: boolean }) {
  const t = useT();
  const [closed, setClosed] = useState(false);
  const over = useSyncExternalStore(never, isOver, () => false);
  const close = () => {
    setClosed(true);
    try {
      localStorage.setItem(CLOSED_KEY, "1");
    } catch {
      // No storage: it stays closed on this page only.
    }
  };
  if (closed || over) return null;
  const first = t("We're updating the Apparule terms on 25 January 2027.");
  const body = t(
    "When we settle a dispute, the refund may be all or part of the price. If we refund an order paid before that day, we refund it in full. An order cancelled after payment is always refunded in full. For orders paid from that day on, a full refund doesn't include Paystack's processing fee, which is added at checkout.",
  );
  const link = (
    <a
      href={TERMS_URL}
      className="inline-flex min-h-6 items-center font-semibold underline underline-offset-4 hover:no-underline"
    >
      {t("Read the terms")}
    </a>
  );
  return (
    <>
      <script dangerouslySetInnerHTML={{ __html: hideScript }} />
      <aside
        aria-label={t("Notice")}
        data-testid="terms-notice"
        className={clsx(
          "border-b border-solid border-ln-line bg-ln-raised text-ln-text [[data-terms-notice=off]_&]:hidden",
          underNav &&
            "relative z-[1] -mb-(--landing-nav-h) pt-(--landing-nav-h)",
        )}
      >
        <Container className="flex items-start gap-3 py-3 text-caption">
          <p className="m-0 hidden min-w-0 flex-1 md:block">
            <strong className="font-semibold">{first}</strong> {body} {link}
          </p>
          <div className="min-w-0 flex-1 md:hidden">
            <p className="m-0">
              <strong className="font-semibold">{first}</strong> {link}
            </p>
            <details>
              <summary className="min-h-6 cursor-pointer py-1 underline underline-offset-4">
                {t("Details")}
              </summary>
              <p className="m-0 pt-1">{body}</p>
            </details>
          </div>
          <IconButton size="sm" aria-label={t("Close")} onClick={close}>
            <CloseGlyph />
          </IconButton>
        </Container>
      </aside>
    </>
  );
}
