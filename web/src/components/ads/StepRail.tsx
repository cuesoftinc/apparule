"use client";

// Step Rail (Figma Step Rail Item): the four steps of a new campaign down the
// left of the console. Done steps and the current one are links; later steps
// wait until the ones before them are answered.
import clsx from "clsx";
import { Check } from "lucide-react";
import Link from "next/link";
import { useT } from "@/i18n/I18nProvider";

export const AD_STEPS = [
  {
    key: "creative",
    title: "Creative",
    sub: "Look and placement",
    caption: "Creative",
  },
  {
    key: "audience",
    title: "Audience",
    sub: "Who sees it",
    caption: "Audience",
  },
  {
    key: "budget",
    title: "Budget and Dates",
    sub: "Spend, currency and schedule",
    caption: "Budget and Dates",
  },
  {
    key: "review",
    title: "Review and Pay",
    sub: "Summary, VAT and payment",
    caption: "Review and Pay",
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
