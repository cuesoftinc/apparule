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

// Every link takes one line, so a column is never narrower than its longest
// link ("Age and parent consent", about 158 px). The bands meet with no gap:
// each rule starts at a band's first width (min-[N]) and holds until the next.
// - Phone: two columns to a line (cols 1 to 2 and 3 to 4) from 375; under
//   375 a two-column span is narrower than the longest link, so each column
//   takes the line.
// - Tablet, 744 to 1179: commercial is three equal thirds across the content
//   (even-3); open source is two columns of four (cols 1 to 4 and 5 to 8)
//   until 834, where a two-column span holds the longest link, then four
//   columns on cols 1 to 2, 3 to 4, 5 to 6 and 7 to 8.
// - Desktop, from 1180: cols 7 to 12 (open source 5 to 12), two each.
const COLUMNS = {
  commercial: {
    group:
      "min-[744px]:grid-cols-3 min-[1180px]:col-[7/13] min-[1180px]:grid-cols-subgrid",
    spans: [
      "min-[375px]:col-[1/3] min-[744px]:col-auto min-[1180px]:col-[1/3]",
      "min-[375px]:col-[3/5] min-[744px]:col-auto min-[1180px]:col-[3/5]",
      "min-[375px]:col-[1/3] min-[744px]:col-auto min-[1180px]:col-[5/7]",
    ],
  },
  openSource: {
    group: "min-[1180px]:col-[5/13]",
    spans: [
      "min-[375px]:col-[1/3] min-[744px]:col-[1/5] min-[834px]:col-[1/3]",
      "min-[375px]:col-[3/5] min-[744px]:col-[5/9] min-[834px]:col-[3/5]",
      "min-[375px]:col-[1/3] min-[744px]:col-[1/5] min-[834px]:col-[5/7]",
      "min-[375px]:col-[3/5] min-[744px]:col-[5/9] min-[834px]:col-[7/9]",
    ],
  },
} as const;

export function LandingFooter({
  homeHref = "",
}: {
  /** Where the home page lives when the footer sits on another route ("/"). */
  homeHref?: string;
} = {}) {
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
              href={`${homeHref}#top`}
              aria-label="Apparule, back to the top"
              className={clsx("rounded-lg", CONTROL, STATE.ghost)}
            >
              <BrandWordmark className="block h-7 w-auto" />
            </a>
            <p className={clsx(ty("body"), "max-w-[320px] text-balance!")}>
              {FOOTER.tagline}
            </p>
          </div>
          <div
            data-footer-columns=""
            className={clsx(
              "col-[1/-1] grid grid-cols-subgrid gap-x-(--ln-gutter) gap-y-8",
              layout.group,
            )}
          >
            {columns.map((column, i) => (
              <nav
                key={column.heading}
                aria-label={column.heading}
                data-footer-column={column.heading}
                className={clsx(
                  "col-[1/-1] flex flex-col gap-1",
                  layout.spans[i],
                )}
              >
                <p className={clsx(ty("label"), "py-1")}>{column.heading}</p>
                <ul className="m-0 flex list-none flex-col p-0">
                  {column.links.map((link) => (
                    <li key={link.label}>
                      <a
                        href={
                          link.href.startsWith("#")
                            ? `${homeHref}${link.href}`
                            : link.href
                        }
                        className={clsx(
                          ty("footerLink"),
                          "block rounded-lg px-2 py-3 whitespace-nowrap",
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
