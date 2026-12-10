import clsx from "clsx";
import { Device } from "./device/Recording";
import { TRUST_PHONES } from "./landing-clips";
import { CheckMark } from "./landing-glyphs";
import { SECTION_COPY, TRUST_CHECKS } from "./landing-content";
import { ty } from "./landing-type";
import { Parallax } from "./motion/Parallax";
import { Reveal } from "./motion/Reveal";
import { Section, SectionHeader } from "./parts";

// Trust (spec C85 P8), header pattern B: the copy and the three checks in
// cols 1 to 6 (1 to 4 on tablets), vertically centred on the one device in
// cols 8 to 11 (5 to 8 on tablets); on phones the copy, the checks, then the
// device centred 40 below. The checks are a plain list with no box: rows of
// one height (72 at desktop, 64 below) with a hairline between them. From
// 1180 a row is the icon, the title and its tag on the column's right edge;
// below 1180 the title and its tag together do not fit one line, so the tag
// sits under the title on its text edge and the title keeps one line
// (balanced over two where the span is narrower than the title).
export function Trust() {
  return (
    <Section id="trust" labelledBy="trust-heading">
      <div
        data-grid="trust"
        className="ln-grid items-center gap-y-10 min-[744px]:gap-y-0"
      >
        <div
          data-trust-copy=""
          className="col-span-full flex flex-col min-[744px]:col-[1/5] min-[1180px]:col-[1/7]"
        >
          <SectionHeader {...SECTION_COPY.trust} titleId="trust-heading" />
          <ul
            data-trust-checks=""
            data-row="trust-checks"
            className="m-0 mt-8 grid list-none auto-rows-fr p-0 min-[744px]:mt-10"
          >
            {TRUST_CHECKS.map((check, index) => (
              <Reveal
                as="li"
                key={check.title}
                step={index + 1}
                data-display=""
                data-trust-check=""
                className={clsx(
                  "flex min-h-16 items-center gap-4 py-3 min-[1180px]:min-h-[72px]",
                  index > 0 && "border-t border-ln-line",
                )}
              >
                <span className="grid size-6 shrink-0 place-items-center rounded-full bg-ln-fits-tint">
                  <CheckMark className="text-ln-fits" />
                </span>
                <span className="flex min-w-0 flex-1 flex-col gap-1 min-[1180px]:flex-row min-[1180px]:items-center min-[1180px]:gap-4">
                  <span
                    data-trust-title=""
                    className={clsx(
                      ty("item"),
                      "min-w-0 text-balance min-[1180px]:flex-1",
                    )}
                  >
                    {check.title}
                  </span>
                  <span
                    data-trust-tag=""
                    className={clsx(
                      ty("caption"),
                      "shrink-0 whitespace-nowrap",
                    )}
                  >
                    {check.trailing}
                  </span>
                </span>
              </Reveal>
            ))}
          </ul>
        </div>
        <Parallax
          amplitude={20}
          data-centred=""
          className={clsx(
            "col-span-full flex justify-center min-[744px]:col-[5/9] min-[1180px]:col-[8/12]",
            // a recording's 56 px control row hangs under the frame; the same
            // space above it keeps the frame itself centred on the copy
            TRUST_PHONES.some((clip) => clip.stage === "recording") &&
              "min-[744px]:pt-14",
          )}
        >
          {TRUST_PHONES.map((clip) => (
            <Reveal key={clip.alt} media>
              <Device clip={clip} size="single" />
            </Reveal>
          ))}
        </Parallax>
      </div>
    </Section>
  );
}
