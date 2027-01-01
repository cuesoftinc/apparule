// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
import { N_ } from "@/i18n/marker";
import type { CSSProperties } from "react";
import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { CopyrightYear } from "@/components/ui/CopyrightYear";
import { isOpenSourceEdition } from "@/lib/edition";
import { FOOTER } from "./landing-content";
import { SIGN_IN_PATH } from "@/lib/support";
import { AccountLink } from "./account-entry";
import { CONTROL, ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import { OPEN_SOURCE_FOOTER_COLUMN } from "./open-source-content";
import { PublicTheme } from "./PublicTheme";
import { Container } from "./parts";

const footerLink = clsx(
  ty("body"),
  "block rounded-lg px-2 py-[11.5px] text-balance",
  CONTROL,
  "hover:bg-ln-hover active:bg-ln-pressed",
);

// Landing Footer (Figma): brand block and three link columns (Explore, Legal,
// Help), a hairline, then the legal line (ruling C39) and the price note.
export function LandingFooter({
  homeHref = "",
}: {
  /** Where the home page lives when the footer sits on another route ("/"). */
  homeHref?: string;
} = {}) {
  const { legal } = FOOTER;
  const columns = isOpenSourceEdition()
    ? [...FOOTER.columns, OPEN_SOURCE_FOOTER_COLUMN]
    : FOOTER.columns;
  return (
    <footer className="border-t border-ln-line bg-ln-surface py-10">
      <Container className="flex flex-col gap-8">
        <div className="flex flex-col justify-between gap-8 lg:flex-row">
          <Reveal className="flex flex-col items-start gap-2">
            <a
              href={`${homeHref}#top`}
              aria-label={N_("Apparule, back to the top")}
              className={clsx(
                "inline-flex min-h-11 items-center rounded-lg",
                CONTROL,
              )}
            >
              <BrandWordmark className="block h-7 w-auto" />
            </a>
            <p className={clsx(ty("body"), "max-w-[320px] text-pretty")}>
              {FOOTER.tagline}
            </p>
          </Reveal>
          <div
            style={{ "--cols": columns.length } as CSSProperties}
            className="-ms-2 grid grid-cols-2 gap-x-8 gap-y-6 min-[744px]:[grid-template-columns:repeat(var(--cols),minmax(0,1fr))] lg:ms-0 lg:w-full lg:max-w-[760px]"
          >
            {columns.map((column) => (
              <Reveal
                as="nav"
                key={column.heading}
                aria-label={column.heading}
                className="flex flex-col gap-1"
              >
                <p className={clsx(ty("label"), "py-1 ps-2")}>
                  {column.heading}
                </p>
                <ul className="m-0 flex list-none flex-col gap-1 p-0">
                  {column.links.map((link) => (
                    <li key={link.label}>
                      {link.href === SIGN_IN_PATH ? (
                        <AccountLink className={footerLink} />
                      ) : (
                        <a
                          href={
                            link.href.startsWith("#")
                              ? `${homeHref}${link.href}`
                              : link.href
                          }
                          className={footerLink}
                        >
                          {link.label}
                        </a>
                      )}
                    </li>
                  ))}
                </ul>
              </Reveal>
            ))}
          </div>
        </div>
        <hr className="m-0 h-px border-0 bg-ln-line" />
        <Reveal
          from="fade"
          className={clsx(
            ty("caption"),
            "flex flex-col justify-between gap-2 min-[744px]:flex-row min-[744px]:items-center",
          )}
        >
          <p className="m-0 text-pretty">
            {legal.before}
            <span className="whitespace-nowrap">{legal.company}</span>{" "}
            <CopyrightYear />
            {legal.middle}
            <a
              href={legal.href}
              target="_blank"
              rel="noreferrer"
              className={clsx(
                "rounded-sm whitespace-nowrap hover:text-ln-text",
                CONTROL,
              )}
            >
              {legal.company}
            </a>
            {legal.after}
          </p>
          <PublicTheme className="-ms-3 min-[744px]:ms-0 min-[744px]:-me-3" />
        </Reveal>
      </Container>
    </footer>
  );
}
