import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { FOOTER } from "./landing-content";
import { FOCUS, LOGO_LINK, MOTION, ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import { OPEN_SOURCE_FOOTER_COLUMN } from "./open-source-content";
import { Container } from "./parts";

// Landing Footer (Figma): brand block and three link columns (Explore, Legal,
// Help; the open-source edition adds a fourth, all on one row from tablets), a hairline, then the legal line (ruling C39) and the price note.
export function LandingFooter() {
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
              href="#top"
              aria-label="Apparule, back to the top"
              className={clsx("rounded-lg", LOGO_LINK, FOCUS)}
            >
              <BrandWordmark className="block h-7 w-auto" />
            </a>
            <p className={clsx(ty("body"), "lg:max-w-[320px]")}>
              {FOOTER.tagline}
            </p>
          </Reveal>
          <div
            data-links="footer"
            className={clsx(
              "grid grid-cols-2 gap-x-8 gap-y-6 lg:flex lg:gap-0",
              columns.length > 3
                ? "min-[744px]:grid-cols-4"
                : "min-[744px]:grid-cols-3",
            )}
          >
            {columns.map((column) => (
              <Reveal
                as="nav"
                key={column.heading}
                aria-label={column.heading}
                className="flex flex-col gap-1"
              >
                <p className={clsx(ty("label"), "py-1 pl-2")}>
                  {column.heading}
                </p>
                <ul className="m-0 flex list-none flex-col gap-1 p-0">
                  {column.links.map((link) => (
                    <li key={link.label}>
                      <a
                        href={link.href}
                        className={clsx(
                          ty("body"),
                          "block rounded-lg px-2 py-[11.5px]",
                          MOTION,
                          FOCUS,
                          "hover:bg-ln-accent-tint hover:text-ln-accent-pressed",
                        )}
                      >
                        {link.label}
                      </a>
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
            "flex flex-col justify-between gap-2 min-[744px]:flex-row",
          )}
        >
          <p className="m-0">
            {legal.before}
            <a
              href={legal.href}
              target="_blank"
              rel="noreferrer"
              className={clsx("rounded-sm hover:text-ln-text", FOCUS)}
            >
              {legal.company}
            </a>
            {legal.middle}
            <a
              href={legal.href}
              target="_blank"
              rel="noreferrer"
              className={clsx("rounded-sm hover:text-ln-text", FOCUS)}
            >
              {legal.company}
            </a>
            {legal.after}
          </p>
        </Reveal>
      </Container>
    </footer>
  );
}
