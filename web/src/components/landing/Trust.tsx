import { Check } from "lucide-react";
import clsx from "clsx";
import { LandingImage } from "./LandingImage";
import { SECTION_COPY, TRUST_CHECKS } from "./landing-content";
import { TYPE } from "./landing-type";
import { Section, SectionHeader } from "./parts";

// Trust: copy, one photo and the three checks on a three-track row (400,
// 240, the rest); stacked on phones and tablets.
export function Trust() {
  return (
    <Section id="trust" tone="ground" labelledBy="trust-heading">
      <div className="grid gap-8 min-[744px]:grid-cols-2 min-[744px]:gap-10 lg:grid-cols-[400px_240px_minmax(0,1fr)]">
        <div className="min-[744px]:col-span-2 lg:col-span-1">
          <SectionHeader {...SECTION_COPY.trust} titleId="trust-heading" />
        </div>
        <div className="aspect-[240/194] overflow-hidden rounded-2xl min-[744px]:aspect-auto min-[744px]:min-h-[194px] lg:min-h-0">
          <LandingImage
            picture="runway-turn"
            sizes="(min-width: 1024px) 240px, (min-width: 744px) 320px, 361px"
            className="size-full object-cover"
            position="50% 15%"
          />
        </div>
        <ul className="m-0 flex list-none flex-col gap-2 rounded-[20px] border border-ln-line bg-ln-raised p-4">
          {TRUST_CHECKS.map((check, index) => (
            <li
              key={check.title}
              className={clsx(
                "flex items-start gap-3 py-3",
                index > 0 && "border-t border-ln-line",
              )}
            >
              <span className="grid size-6 shrink-0 place-items-center rounded-full bg-ln-fits-tint">
                <Check
                  aria-hidden="true"
                  strokeWidth={2}
                  className="size-3.5 text-ln-fits"
                />
              </span>
              <span className={clsx(TYPE.bodyStrong, "min-w-0 flex-1")}>
                {check.title}
              </span>
              <span className={clsx(TYPE.caption, "whitespace-nowrap")}>
                {check.trailing}
              </span>
            </li>
          ))}
        </ul>
      </div>
    </Section>
  );
}
