import clsx from "clsx";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { isOpenSourceEdition } from "@/lib/edition";
import { FOOTER } from "./landing-content";
import { CONTROL, EDGE, STATE, ty } from "./landing-type";
import { OPEN_SOURCE_FOOTER_COLUMN } from "./open-source-content";
import { Container } from "./parts";

// Landing Footer (spec C85 P10): on the landing grid, the brand block, then
// the link columns (Explore, Legal, Help, and Open Source in that edition),
// a hairline, then the legal line (ruling C39). Padding 64 on top and 48
// below; 32 between the brand and the columns where they stack, 40 to the
// hairline, 24 to the legal line. Link rows are 44 tall, their text on the
// column edge and their hover fill 8 px past it (EDGE.link). Nothing in the
// footer moves; its links change colour only.

// The link columns sit in their own subgrid of the landing grid: under 744
// two to a line on the phone's 4 columns; from 834 two columns each, from the
// first (cols 1 to 2, 3 to 4, 5 to 6 and 7 to 8), at desktop in cols 7 to 12
// (open source 5 to 12). From 744 to 833 a two-column span (151 at 744) is
// narrower than "Age and parent consent", so the columns leave the subgrid
// for one row across the content: three equal thirds (even-3, 208 at 744),
// or in open source four columns, each at least its longest link wide.
const COLUMNS = {
  commercial: {
    group: "min-[744px]:max-[833px]:grid-cols-3 min-[1180px]:col-[7/13]",
    spans: [
      "col-[1/3] min-[744px]:col-auto min-[834px]:col-[1/3]",
      "col-[3/5] min-[744px]:col-auto min-[834px]:col-[3/5]",
      "col-[1/3] min-[744px]:col-auto min-[834px]:col-[5/7]",
    ],
  },
  openSource: {
    group:
      "min-[744px]:max-[833px]:grid-cols-[repeat(4,minmax(max-content,1fr))] min-[1180px]:col-[5/13]",
    spans: [
      "col-[1/3] min-[744px]:col-auto min-[834px]:col-[1/3]",
      "col-[3/5] min-[744px]:col-auto min-[834px]:col-[3/5]",
      "col-[1/3] min-[744px]:col-auto min-[834px]:col-[5/7]",
      "col-[3/5] min-[744px]:col-auto min-[834px]:col-[7/9]",
    ],
  },
} as const;

export function LandingFooter() {
  const { legal } = FOOTER;
  const openSource = isOpenSourceEdition();
  const columns = openSource
    ? [...FOOTER.columns, OPEN_SOURCE_FOOTER_COLUMN]
    : FOOTER.columns;
  const layout = openSource ? COLUMNS.openSource : COLUMNS.commercial;
  return (
    <footer className="bg-ln-ground pt-16 pb-12">
      <Container>
        <div className="ln-grid gap-y-8" data-grid="footer">
          <div
            data-footer-brand=""
            className="col-[1/-1] flex flex-col items-start gap-2 min-[1180px]:col-[1/5]"
          >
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
          <div
            data-footer-columns=""
            className={clsx(
              "col-[1/-1] grid grid-cols-subgrid gap-y-8 min-[744px]:max-[833px]:gap-x-5",
              layout.group,
            )}
          >
            {columns.map((column, i) => (
              <nav
                key={column.heading}
                aria-label={column.heading}
                data-footer-column={column.heading}
                className={clsx("flex flex-col gap-1", layout.spans[i])}
              >
                <p className={clsx(ty("label"), "py-1")}>{column.heading}</p>
                <ul className="m-0 flex list-none flex-col p-0">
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
        <hr className="m-0 mt-10 h-px border-0 bg-ln-line" />
        <p data-footer-legal="" className={clsx(ty("caption"), "m-0 mt-6")}>
          {legal.before}
          <a
            href={legal.href}
            target="_blank"
            rel="noreferrer"
            className={clsx(
              "rounded-sm whitespace-nowrap",
              CONTROL,
              STATE.ghost,
            )}
          >
            {legal.company}
          </a>
          {legal.middle}
          <a
            href={legal.href}
            target="_blank"
            rel="noreferrer"
            className={clsx(
              "rounded-sm whitespace-nowrap",
              CONTROL,
              STATE.ghost,
            )}
          >
            {legal.company}
          </a>
          {legal.after}
        </p>
      </Container>
    </footer>
  );
}
