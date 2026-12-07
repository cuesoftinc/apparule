import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { FOOTER } from "./landing-content";
import { CONTROL, EDGE, STATE, ty } from "./landing-type";
import { OPEN_SOURCE_FOOTER_COLUMN } from "./open-source-content";
import { Container } from "./parts";

// Landing Footer (Figma): brand block and three link columns (Explore, Legal,
// Help), a hairline, then the legal line (ruling C39). Nothing in the footer
// moves; its links change colour only. A link's text sits on its column
// edge and its hover fill reaches 8 px past it (EDGE.link).
export function LandingFooter() {
  const { legal } = FOOTER;
  const columns = isOpenSourceEdition()
    ? [...FOOTER.columns, OPEN_SOURCE_FOOTER_COLUMN]
    : FOOTER.columns;
  return (
    <footer className="border-t border-ln-line bg-ln-ground py-10">
      <Container className="flex flex-col gap-8">
        <div className="flex flex-col justify-between gap-8 lg:flex-row">
          <div className="flex flex-col items-start gap-2">
            <a
              href="#top"
              aria-label="Apparule, back to the top"
              className={clsx("rounded-lg", CONTROL, STATE.ghost)}
            >
              <BrandWordmark className="block h-7 w-auto" />
            </a>
            <p className={clsx(ty("body"), "max-w-[320px]")}>
              {FOOTER.tagline}
            </p>
          </div>
          <div className="grid grid-cols-2 gap-x-8 gap-y-6 min-[744px]:grid-cols-3 lg:flex lg:gap-x-4">
            {columns.map((column) => (
              <nav
                key={column.heading}
                aria-label={column.heading}
                className="flex flex-col gap-1"
              >
                <p className={clsx(ty("label"), "py-1")}>{column.heading}</p>
                <ul className="m-0 flex list-none flex-col gap-1 p-0">
                  {column.links.map((link) => (
                    <li key={link.label}>
                      <a
                        href={link.href}
                        className={clsx(
                          ty("footerLink"),
                          "block rounded-lg px-2 py-3",
                          EDGE.link,
                          CONTROL,
                          STATE.link,
                        )}
                      >
                        {link.label}
                      </a>
                    </li>
                  ))}
                </ul>
              </nav>
            ))}
          </div>
        </div>
        <hr className="m-0 h-px border-0 bg-ln-line" />
        <div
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
              className={clsx("rounded-sm", CONTROL, STATE.ghost)}
            >
              {legal.company}
            </a>
            {legal.middle}
            <a
              href={legal.href}
              target="_blank"
              rel="noreferrer"
              className={clsx("rounded-sm", CONTROL, STATE.ghost)}
            >
              {legal.company}
            </a>
            {legal.after}
          </p>
        </div>
      </Container>
    </footer>
  );
}
