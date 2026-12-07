"use client";

// Shared pane parts: header with optional back, skeleton rows, the error
// state and the underline field used by every settings form (Figma Web 09).
import { useId, type ReactNode } from "react";
import clsx from "clsx";
import { AlertCircle, ChevronLeft, type LucideIcon } from "lucide-react";
import { Button } from "@/components/ui/Button";

export function PaneHeader({
  title,
  onBack,
  backLabel = "Back",
  hideBackOnWide = false,
  headingLevel = 2,
}: {
  title: string;
  onBack?: () => void;
  backLabel?: string;
  /** The list pane is beside this one, so the back arrow only shows on a phone. */
  hideBackOnWide?: boolean;
  headingLevel?: 1 | 2;
}) {
  const Heading = headingLevel === 1 ? "h1" : "h2";
  // Under 744 the phone header (title centred, arrow at the left); from 744
  // the pane title (Title/20) sits left at the pane's content edge, the
  // arrow before it only while the list is not beside the pane (under 880).
  return (
    <header
      data-pane-header=""
      className={clsx(
        "relative flex h-[67px] shrink-0 items-end justify-center px-4 pb-2.5",
        "md:h-auto md:min-h-10 md:items-center md:justify-start md:gap-3 md:pb-0",
      )}
    >
      {onBack ? (
        <button
          type="button"
          onClick={onBack}
          aria-label={backLabel}
          className={clsx(
            "absolute left-3 top-[26px] grid size-10 shrink-0 cursor-pointer place-items-center rounded-pill text-text",
            "transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none",
            "md:static md:-ml-2",
            hideBackOnWide && "min-[880px]:hidden",
          )}
        >
          <ChevronLeft size={24} aria-hidden />
        </button>
      ) : null}
      <Heading className="truncate text-body-lg font-semibold text-text md:min-w-0 md:flex-1 md:font-display md:text-title">
        {title}
      </Heading>
    </header>
  );
}

/**
 * A designer-only pane (Payout Account, Earnings) for a customer: the line
 * and Become a Designer, centred in the pane; from 744 the state's glyph
 * disc above them, as the app's other empty states draw it.
 */
export function DesignerOnlyState({
  icon: Icon,
  line,
  onBecome,
}: {
  icon: LucideIcon;
  line: string;
  onBecome: () => void;
}) {
  return (
    <div
      data-testid="designer-only"
      className="flex flex-1 flex-col items-center justify-center gap-3 px-6 py-16 text-center"
    >
      <span
        aria-hidden
        className="mb-1 hidden size-16 place-items-center rounded-pill bg-accent-tint text-accent md:grid"
      >
        <Icon size={24} strokeWidth={1.5} />
      </span>
      <p className="text-body text-text-2 md:max-w-[320px]">{line}</p>
      <Button kind="gradient-primary" onClick={onBecome}>
        Become a Designer
      </Button>
    </div>
  );
}

/** Readable width for a pane's form on tablet and desktop. */
export const PANE_FORM = "md:max-w-[528px]";

/** One skeleton block: same shimmer as Skeleton, sized by the caller. */
export function Bone({ className }: { className?: string }) {
  return (
    <div
      aria-hidden="true"
      className={clsx(
        "relative overflow-hidden bg-border/50",
        "after:absolute after:inset-0 after:-translate-x-full after:bg-gradient-to-r after:from-transparent after:via-white/8 after:to-transparent",
        "after:animate-[shimmer_1.2s_linear_infinite] motion-reduce:after:animate-none",
        className,
      )}
    />
  );
}

/** Eight rows of circle, two lines and a trailing block (list loading). */
export function ListSkeleton({
  rows = 8,
  bare = false,
}: {
  rows?: number;
  /** Inside a skeleton that already announces the load. */
  bare?: boolean;
}) {
  return (
    <div
      aria-busy={bare ? undefined : "true"}
      aria-label={bare ? undefined : "Loading"}
      role={bare ? undefined : "status"}
      className="flex flex-col gap-6 px-4 py-2"
    >
      {Array.from({ length: rows }, (_, i) => (
        <div key={i} className="flex items-center gap-4">
          <Bone className="size-11 shrink-0 rounded-pill" />
          <div className="flex flex-1 flex-col gap-2">
            <Bone className="h-3 w-[200px] max-w-full rounded-pill" />
            <Bone className="h-3 w-[120px] max-w-full rounded-pill" />
          </div>
          <Bone className="size-11 shrink-0 rounded-xl" />
        </div>
      ))}
    </div>
  );
}

/**
 * Settings rows loading, drawn as the loaded rows are (SectionHead, then
 * SettingsRow: 24 px icon, title and detail lines, chevron or switch), one count per
 * section. Under 744 the phone keeps its ListSkeleton.
 */
export function RowsSkeleton({
  sections,
  trailing = "chevron",
  detail = true,
}: {
  sections: number[];
  /** What each loaded row ends with. */
  trailing?: "chevron" | "switch";
  /** The loaded rows carry a detail line under the title. */
  detail?: boolean;
}) {
  return (
    <div
      aria-busy="true"
      aria-label="Loading"
      role="status"
      data-testid="rows-skeleton"
      className="flex flex-col"
    >
      <div className="md:hidden">
        <ListSkeleton bare />
      </div>
      <div className="hidden flex-col pb-6 md:flex">
        {sections.map((rows, s) => (
          <div key={s} className="flex flex-col">
            <div
              data-skeleton-head=""
              className="box-content flex h-5 items-center px-4 pb-3 pt-4"
            >
              <Bone className="h-3.5 w-20 rounded-pill" />
            </div>
            {Array.from({ length: rows }, (_, i) => (
              <div
                key={i}
                className="flex min-h-14 items-center gap-3 px-4 py-2"
              >
                <Bone className="size-6 shrink-0 rounded-md" />
                <div className="flex min-w-0 flex-1 flex-col gap-1.5">
                  <Bone className="h-3.5 w-36 max-w-full rounded-pill" />
                  {detail ? (
                    <Bone className="h-3 w-52 max-w-full rounded-pill" />
                  ) : null}
                </div>
                <Bone
                  className={
                    trailing === "switch"
                      ? "h-6 w-11 shrink-0 rounded-pill"
                      : "size-5 shrink-0 rounded-md"
                  }
                />
              </div>
            ))}
          </div>
        ))}
      </div>
    </div>
  );
}

/** Field-shaped blocks (form loading). */
export function FormSkeleton({ fields = 4 }: { fields?: number }) {
  return (
    <div
      aria-busy="true"
      aria-label="Loading"
      role="status"
      className="flex max-w-[361px] flex-col gap-4 px-4 py-2"
    >
      {Array.from({ length: fields }, (_, i) => (
        <div key={i} className="flex flex-col gap-2">
          <Bone className="h-3 w-20 rounded-pill" />
          <Bone className="h-[52px] rounded-xl" />
        </div>
      ))}
    </div>
  );
}

export function PaneError({
  title,
  onRetry,
  extra,
}: {
  title: string;
  onRetry: () => void;
  extra?: ReactNode;
}) {
  return (
    <div
      role="alert"
      className="flex flex-1 flex-col items-center justify-center gap-2 px-6 py-16 text-center"
    >
      <span className="mb-2 grid size-16 place-items-center rounded-pill bg-text/5 text-error">
        <AlertCircle size={28} strokeWidth={1.5} aria-hidden />
      </span>
      <p className="font-display text-body-lg font-semibold text-text">
        {title}
      </p>
      <p className="text-body text-text-2">
        Check your connection and try again.
      </p>
      <div className="pt-2">
        <Button kind="gradient-primary" className="min-w-40" onClick={onRetry}>
          Try Again
        </Button>
      </div>
      {extra}
    </div>
  );
}

/** Underline field: small label above, value, hairline below. */
export function LineField({
  label,
  helper,
  error,
  children,
  className,
}: {
  label: string;
  helper?: string;
  error?: string;
  children: (ids: { id: string; describedBy: string | undefined }) => ReactNode;
  className?: string;
}) {
  const id = useId();
  const noteId = `${id}-note`;
  const note = error ?? helper;
  return (
    <div className={clsx("flex flex-col", className)}>
      <label htmlFor={id} className="text-caption font-semibold text-text">
        {label}
      </label>
      {children({ id, describedBy: note ? noteId : undefined })}
      {note ? (
        <p
          id={noteId}
          className={clsx(
            "pt-1 text-caption",
            error ? "text-error" : "text-text-2",
          )}
        >
          {note}
        </p>
      ) : null}
    </div>
  );
}

export const lineInputClass = (error?: boolean) =>
  clsx(
    "h-14 w-full border-0 border-b bg-transparent px-0 text-body-lg text-text outline-none",
    "placeholder:text-text-2 transition-colors duration-120 ease-standard motion-reduce:transition-none",
    "focus-visible:border-b-2 focus-visible:border-accent-start",
    error ? "border-error" : "border-border",
  );
