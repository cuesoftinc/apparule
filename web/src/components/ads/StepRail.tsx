"use client";

// Step Rail (Figma Step Rail Item): the four steps of a new campaign down the
// left of the console. Done steps and the current one are links; later steps
// wait until the ones before them are answered.
import clsx from "clsx";
import { Check } from "@/components/icons";
import Link from "next/link";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export const AD_STEPS = [
  {
    key: "creative",
    title: N_("Creative"),
    sub: N_("Look and placement"),
    caption: N_("Creative"),
  },
  {
    key: "audience",
    title: N_("Audience"),
    sub: N_("Who sees it"),
    caption: N_("Audience"),
  },
  {
    key: "budget",
    title: N_("Budget and Dates"),
    sub: N_("Spend, currency and schedule"),
    caption: N_("Budget and Dates"),
  },
  {
    key: "review",
    title: N_("Review and Pay"),
    sub: N_("Summary, VAT and payment"),
    caption: N_("Review and Pay"),
  },
] as const;

export type AdStepKey = (typeof AD_STEPS)[number]["key"];

export const stepHref = (key: AdStepKey) => `/dashboard/ads/new/${key}`;

export function StepRail({
  current,
  reachable,
}: {
  current: number;
  /** The furthest step a link may open. */
  reachable: number;
}) {
  const t = useT();
  return (
    <nav aria-label={t("New campaign steps")}>
      <ol className="flex flex-col gap-1">
        {AD_STEPS.map((step, i) => {
          const done = i < current;
          const active = i === current;
          const open = i <= reachable;
          const body = (
            <>
              <span
                aria-hidden
                className={clsx(
                  "grid size-7 shrink-0 place-items-center rounded-pill text-caption font-semibold",
                  active
                    ? "bg-accent text-on-accent"
                    : done
                      ? "bg-accent-tint text-accent"
                      : "bg-raised text-text-2",
                )}
              >
                {done ? <Check size={16} /> : i + 1}
              </span>
              <span className="flex min-w-0 flex-col">
                <span
                  className={clsx(
                    "text-body",
                    active ? "font-semibold text-text" : "text-text-2",
                  )}
                >
                  {step.title}
                </span>
                <span className="text-micro text-text-2">{step.sub}</span>
              </span>
            </>
          );
          const rowClass = clsx(
            "flex items-center gap-3 rounded-card px-3 py-2.5",
            active && "bg-accent-tint",
          );
          return (
            <li key={step.key}>
              {open ? (
                <Link
                  href={stepHref(step.key)}
                  aria-current={active ? "step" : undefined}
                  className={clsx(
                    rowClass,
                    "cursor-pointer transition-colors duration-120 ease-standard motion-reduce:transition-none",
                    !active && "hover:bg-hover active:bg-pressed",
                  )}
                >
                  {body}
                </Link>
              ) : (
                <span
                  aria-disabled="true"
                  className={clsx(rowClass, "cursor-not-allowed")}
                >
                  {body}
                </span>
              )}
            </li>
          );
        })}
      </ol>
    </nav>
  );
}
