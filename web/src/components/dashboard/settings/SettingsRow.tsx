"use client";

// Flat settings row (Figma Web 09): icon, title, one-line detail, optional
// value and chevron. A link, a button or (with neither) plain content. A
// detail that must be read whole (an email address) wraps instead of
// truncating, with an optional second line under it (note).
import Link from "next/link";
import clsx from "clsx";
import { ChevronRight, type LucideIcon } from "lucide-react";
import type { ReactNode } from "react";
import { SELECTED_ROW } from "@/components/ui/selected-row";
import { useTranslateNode } from "@/i18n/I18nProvider";

export interface SettingsRowProps {
  icon?: LucideIcon;
  title: string;
  subtitle?: string;
  /** The subtitle wraps at any character instead of truncating. */
  wrapSubtitle?: boolean;
  /** A second detail line under the subtitle. */
  note?: string;
  value?: string;
  href?: string;
  external?: boolean;
  onClick?: () => void;
  /** The pane this row opened is showing. */
  selected?: boolean;
  danger?: boolean;
  chevron?: boolean;
  disabled?: boolean;
  testId?: string;
  trailing?: ReactNode;
}

export function SettingsRow({
  icon: Icon,
  title,
  subtitle,
  wrapSubtitle = false,
  note,
  value,
  href,
  external = false,
  onClick,
  selected = false,
  danger = false,
  chevron,
  disabled = false,
  testId,
  trailing,
}: SettingsRowProps) {
  const tn = useTranslateNode();
  const interactive = Boolean(href || onClick);
  const showChevron = chevron ?? interactive;
  const body = (
    <>
      {Icon ? (
        <Icon
          size={24}
          strokeWidth={1.5}
          aria-hidden
          className={clsx("shrink-0", danger ? "text-error" : "text-text")}
        />
      ) : null}
      <span className="flex min-w-0 flex-1 flex-col">
        <span
          className={clsx(
            "truncate text-body",
            danger ? "text-error" : "text-text",
          )}
        >
          {tn(title)}
        </span>
        {subtitle ? (
          <span
            className={clsx(
              "text-micro text-text-2",
              wrapSubtitle ? "[overflow-wrap:anywhere]" : "truncate",
            )}
          >
            {tn(subtitle)}
          </span>
        ) : null}
        {note ? (
          <span className="truncate text-micro text-text-2">{tn(note)}</span>
        ) : null}
      </span>
      {value ? (
        <span className="shrink-0 text-body text-text-2">{tn(value)}</span>
      ) : null}
      {trailing}
      {showChevron ? (
        <ChevronRight size={20} aria-hidden className="shrink-0 text-text-2" />
      ) : null}
    </>
  );
  const classes = clsx(
    "flex min-h-14 w-full items-center gap-3 px-4 py-2 text-start",
    "transition-colors duration-120 ease-standard motion-reduce:transition-none",
    interactive &&
      !disabled &&
      "cursor-pointer hover:bg-text/5 active:bg-text/10",
    disabled && "cursor-not-allowed opacity-40",
    selected && SELECTED_ROW,
  );
  if (href && !disabled) {
    return external ? (
      <a
        href={href}
        target="_blank"
        rel="noreferrer"
        className={classes}
        data-testid={testId}
      >
        {body}
      </a>
    ) : (
      <Link
        href={href}
        className={classes}
        aria-current={selected ? "page" : undefined}
        data-testid={testId}
      >
        {body}
      </Link>
    );
  }
  if (onClick) {
    return (
      <button
        type="button"
        onClick={onClick}
        disabled={disabled}
        className={classes}
        data-testid={testId}
      >
        {body}
      </button>
    );
  }
  return (
    <div className={classes} data-testid={testId}>
      {body}
    </div>
  );
}

/** Section title above a group of rows. */
export function SectionHead({ children }: { children: ReactNode }) {
  const tn = useTranslateNode();
  return (
    <h2 className="px-4 pb-3 pt-4 text-body font-semibold text-text">
      {tn(children)}
    </h2>
  );
}
