"use client";

// SectionHead — the heading of a section of a screen: its title and, at the
// far end, a See All link or a row of actions. `label` is the quiet list
// label (Notifications, Studio, a report's parts), `display` the Explore and
// Live heading that grows to the display face from 744, `title` the page
// body's column heading with its actions (a client's sections). The caller's
// className sets the spacing around it.
import Link from "next/link";
import clsx from "clsx";
import type { ReactNode } from "react";
import { ChevronRight } from "@/components/icons";
import { Pressable } from "./Pressable";
import { useT } from "@/i18n/I18nProvider";

export type SectionHeadVariant = "label" | "display" | "title";

const TITLE: Record<SectionHeadVariant, string> = {
  label: "text-body font-semibold text-text",
  display: "text-body font-semibold text-text md:font-display md:text-title",
  title:
    "min-w-0 flex-1 truncate font-display text-title font-semibold text-text",
};

export interface SectionHeadProps {
  title: ReactNode;
  variant?: SectionHeadVariant;
  /** The See All link: a page, or a handler. */
  seeAll?: { label?: string; href?: string; onClick?: () => void };
  /** Controls at the far end, in place of the link. */
  actions?: ReactNode;
  className?: string;
}

export function SectionHead({
  title,
  variant = "label",
  seeAll,
  actions,
  className,
}: SectionHeadProps) {
  const t = useT();
  // From 744 the link's padding bleeds, so it ends on the content edge.
  const link =
    "flex h-9 cursor-pointer items-center gap-0.5 rounded-pill px-2 md:-me-2 text-micro font-medium text-text-2 transition-colors duration-120 ease-standard hover:bg-hover hover:text-text active:bg-pressed motion-reduce:transition-none";
  const label = seeAll?.label ?? t("See All");
  return (
    <div
      className={clsx(
        "flex items-center justify-between",
        variant === "title" && "min-h-10 gap-3",
        className,
      )}
    >
      <h2 className={TITLE[variant]}>{title}</h2>
      {seeAll?.href ? (
        <Link href={seeAll.href} className={link}>
          {label}
          <ChevronRight size={16} aria-hidden />
        </Link>
      ) : seeAll?.onClick ? (
        <Pressable type="button" onClick={seeAll.onClick} className={link}>
          {label}
          <ChevronRight size={16} aria-hidden />
        </Pressable>
      ) : (
        actions
      )}
    </div>
  );
}
