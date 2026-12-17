"use client";

// Flat settings row (Figma Web 09): icon, title, one-line detail, optional
// value and chevron. A link, a button or (with neither) plain content. A
// detail that must be read whole (an email address) wraps instead of
// truncating, with an optional second line under it (note).
import { Pressable } from "@/components/ui/Pressable";
import Link from "next/link";
import clsx from "clsx";
import { ChevronRight, type IconComponent } from "@/components/icons";
import type { ReactNode } from "react";
import { SELECTED_ROW } from "@/components/ui/selected-row";
import { Bone } from "@/components/ui/Skeleton";

export interface SettingsRowProps {
  icon?: IconComponent;
  title: string;
  subtitle?: string;
  /** The subtitle wraps at any character instead of truncating. */
  wrapSubtitle?: boolean;
  /** The title and subtitle wrap to lines instead of truncating; on by default beside a switch or control. */
  wrap?: boolean;
  /** A second detail line under the subtitle. */
  note?: string;
  value?: string;
  /** The value is still being read: its slot holds a bone at the loaded width, so the rows below never move. */
  valueLoading?: boolean;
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
  wrap,
  note,
  value,
  valueLoading = false,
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
  const interactive = Boolean(href || onClick);
  const showChevron = chevron ?? interactive;
  const wrapped = wrap ?? Boolean(trailing);
  const body = (
    <>
      {Icon ? (
        <Icon
          size={24}
          aria-hidden
          className={clsx("shrink-0", danger ? "text-error" : "text-text")}
        />
      ) : null}
      <span className="flex min-w-0 flex-1 flex-col">
        <span
          className={clsx(
            "text-body-lg",
            wrapped ? "[overflow-wrap:anywhere]" : "truncate",
            danger ? "text-error" : "text-text",
          )}
        >
          {title}
        </span>
        {subtitle ? (
          <span
            className={clsx(
              "text-micro text-text-2",
              wrapSubtitle || wrapped ? "[overflow-wrap:anywhere]" : "truncate",
            )}
          >
            {subtitle}
          </span>
        ) : null}
        {note ? (
          <span
            className={clsx(
              "text-micro text-text-2",
              wrapped ? "[overflow-wrap:anywhere]" : "truncate",
            )}
          >
            {note}
          </span>
        ) : null}
      </span>
      {valueLoading ? (
        <span data-testid="settings-row-value-skeleton" className="shrink-0">
          <Bone className="h-4 w-16 rounded-pill" />
        </span>
      ) : value ? (
        <span className="shrink-0 text-body text-text-2">{value}</span>
      ) : null}
      {trailing}
      {showChevron ? (
        <ChevronRight size={20} aria-hidden className="shrink-0 text-text-2" />
      ) : null}
    </>
  );
  const classes = clsx(
    "flex min-h-14 w-full items-center gap-3 px-page py-2 text-start",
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
        target={/^(mailto|tel):/.test(href) ? undefined : "_blank"}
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
      <Pressable
        type="button"
        onClick={onClick}
        disabled={disabled}
        className={classes}
        data-testid={testId}
      >
        {body}
      </Pressable>
    );
  }
  return (
    <div className={classes} data-testid={testId}>
      {body}
    </div>
  );
}

/** Section title above a group of rows. */
export function GroupTitle({ children }: { children: ReactNode }) {
  return (
    <h2 className="px-page pb-3 pt-4 text-body font-semibold text-text">
      {children}
    </h2>
  );
}
