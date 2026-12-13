"use client";

// Shared pane parts: header with optional back, skeleton rows, the error
// state and the underline field used by every settings form (Figma Web 09).
import { Bone } from "@/components/ui/Skeleton";
import { IconButton } from "@/components/ui/IconButton";
import { PHONE_TOP_BAR } from "@/components/ui/FloatingBar";
import { useHideOnScroll } from "@/components/ui/useHideOnScroll";
import { type ReactNode } from "react";
import clsx from "clsx";
import {
  CircleAlert,
  ChevronLeft,
  type IconComponent,
} from "@/components/icons";
import { Button } from "@/components/ui/Button";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export function PaneHeader({
  title,
  onBack,
  backLabel = N_("Back"),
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
  const { barProps } = useHideOnScroll({ below: 744 });
  // Under 744 the phone header (title centred, arrow at the left); from 744
  // the title sits left at the pane's content edge: the page's Title/24 with
  // its arrow while the pane is the page (744 to 879), and the pane's
  // Title/20 beside the list from 880, as Orders and Ads draw them. The
  // arrow's glyph, not its hit area, starts on the edge.
  return (
    <header
      {...barProps}
      data-pane-header=""
      className={clsx(
        PHONE_TOP_BAR,
        "flex h-top-bar shrink-0 items-center justify-center px-page",
        "md:h-auto md:min-h-10 md:justify-start md:gap-3 md:pb-0",
      )}
    >
      {onBack ? (
        <IconButton
          size="md"
          type="button"
          onClick={onBack}
          aria-label={backLabel}
          className={clsx(
            "absolute start-3 top-2 shrink-0",
            "md:static md:-my-0.5 md:-ms-4.5 md:-me-0.5",
            hideBackOnWide && "min-[880px]:hidden",
          )}
        >
          <ChevronLeft size={24} aria-hidden />
        </IconButton>
      ) : null}
      <Heading className="truncate text-body-lg font-semibold text-text md:min-w-0 md:flex-1 md:font-display md:text-title-lg min-[880px]:text-title">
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
  icon: IconComponent;
  line: string;
  onBecome: () => void;
}) {
  const t = useT();
  return (
    <div
      data-testid="designer-only"
      className="flex flex-1 flex-col items-center justify-center gap-3 px-6 py-16 text-center"
    >
      <span
        aria-hidden
        className="mb-1 hidden size-16 place-items-center rounded-pill bg-accent-tint text-accent md:grid"
      >
        <Icon size={24} />
      </span>
      <p className="text-body text-text-2 md:max-w-[320px]">{line}</p>
      <Button kind="primary" onClick={onBecome}>
        {t("Become a Designer")}
      </Button>
    </div>
  );
}

/**
 * Readable width for a pane's form beside the Settings list (from 880),
 * starting at the pane's left edge under its title;
 * under 880 the pane is the page and its form takes the content column, as
 * the other money and console pages do at iPad widths.
 */
export const PANE_FORM = "min-[880px]:w-full min-[880px]:max-w-[528px]";

/** Eight rows of circle, two lines and a trailing block (list loading). */
export function ListSkeleton({
  rows = 8,
  bare = false,
}: {
  rows?: number;
  /** Inside a skeleton that already announces the load. */
  bare?: boolean;
}) {
  const t = useT();
  return (
    <div
      aria-busy={bare ? undefined : "true"}
      aria-label={bare ? undefined : t("Loading")}
      role={bare ? undefined : "status"}
      className="flex flex-col gap-6 px-page py-2"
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
 * Settings rows loading, drawn as the loaded rows are (GroupTitle, then
 * SettingsRow: 24 px icon, title and detail lines, chevron or switch), one count per
 * section. Under 744 the phone keeps its ListSkeleton.
 */
export function RowsSkeleton({
  sections,
  trailing = "chevron",
  detail = true,
  head = true,
}: {
  sections: number[];
  /** Each section opens with its title (a next page continues the rows, with no title). */
  head?: boolean;
  /** What each loaded row ends with. */
  trailing?: "chevron" | "switch";
  /** The loaded rows carry a detail line under the title. */
  detail?: boolean;
}) {
  const t = useT();
  return (
    <div
      aria-busy="true"
      aria-label={t("Loading")}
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
            {head ? (
              <div
                data-skeleton-head=""
                className="box-content flex h-5 items-center px-page pb-3 pt-4"
              >
                <Bone className="h-3.5 w-20 rounded-pill" />
              </div>
            ) : null}
            {Array.from({ length: rows }, (_, i) => (
              <div
                key={i}
                className="flex min-h-14 items-center gap-3 px-page py-2"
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

/** A field of a loading form: a plain underline field, one with a helper
 * line under it, or a two-line one (Bio). */
export type FormSkeletonField = "line" | "helper" | "tall";

/**
 * Form loading. Under 744 the phone's field-shaped blocks; from 744 the
 * loaded form's own boxes, as Field draws them, at the form's width and
 * edge: the avatar (Edit Profile), the intro lines, each field's label line,
 * its 56 px underline (and helper line), and the submit button under them.
 */
export function PaneFormSkeleton({
  fields = 4,
  avatar = false,
  intro = 0,
  action = true,
  boxed = false,
}: {
  /** A count of plain fields, or each field's shape. */
  fields?: number | FormSkeletonField[];
  /** The loaded form opens with the avatar (Edit Profile). */
  avatar?: boolean;
  /** Lines of intro text above the fields. */
  intro?: number;
  /** The loaded form ends with its submit button. */
  action?: boolean;
  /** The loaded fields are boxed inputs under a label (Edit Profile), not underlined rows. */
  boxed?: boolean;
}) {
  const t = useT();
  const shapes: FormSkeletonField[] =
    typeof fields === "number" ? Array(fields).fill("line") : fields;
  return (
    <div aria-busy="true" aria-label={t("Loading")} role="status">
      <div className="flex max-w-[361px] flex-col gap-4 px-page py-2 md:hidden">
        {shapes.map((_, i) => (
          <div key={i} className="flex flex-col gap-2">
            <Bone className="h-3 w-20 rounded-pill" />
            <Bone className="h-[52px] rounded-xl" />
          </div>
        ))}
      </div>
      <div
        data-testid="form-skeleton-wide"
        className={clsx(
          "hidden flex-col gap-3 px-page pb-8 pt-6 md:flex",
          PANE_FORM,
        )}
      >
        {avatar && boxed ? (
          <div className="flex flex-col items-center gap-2 py-2">
            <Bone className="size-24 rounded-pill" />
            <span className="flex h-11 items-center">
              <Bone className="h-3.5 w-24 rounded-pill" />
            </span>
          </div>
        ) : avatar ? (
          <div className="py-2">
            <Bone className="size-24 rounded-pill" />
          </div>
        ) : null}
        {intro > 0 ? (
          <div className="flex flex-col">
            {Array.from({ length: intro }, (_, i) => (
              <span key={i} className="flex h-[22px] items-center">
                <Bone
                  className={clsx(
                    "h-3.5 rounded-pill",
                    i === intro - 1 ? "w-3/5" : "w-full",
                  )}
                />
              </span>
            ))}
          </div>
        ) : null}
        {boxed
          ? shapes.map((shape, i) => (
              <div key={i} className="flex flex-col gap-1.5">
                <span className="flex h-5 items-center">
                  <Bone className="h-3 w-20 rounded-pill" />
                </span>
                <div className="flex flex-col gap-1">
                  <Bone
                    className={clsx(
                      "w-full rounded-card",
                      shape === "tall" ? "h-[90px]" : "h-11",
                    )}
                  />
                  {shape === "helper" ? (
                    <span className="flex h-[18px] items-center">
                      <Bone className="h-3 w-40 rounded-pill" />
                    </span>
                  ) : null}
                </div>
              </div>
            ))
          : null}
        {boxed
          ? null
          : shapes.map((shape, i) => (
              <div key={i} className="flex flex-col">
                <span className="flex h-[18px] items-center">
                  <Bone className="h-3 w-20 rounded-pill" />
                </span>
                <div
                  className={clsx(
                    "flex border-b border-border",
                    shape === "tall"
                      ? "min-h-[76px] py-4"
                      : "h-14 items-center",
                  )}
                >
                  <Bone className="h-4 w-40 max-w-full rounded-pill" />
                </div>
                {shape === "helper" ? (
                  <span className="flex h-[22px] items-center pt-1">
                    <Bone className="h-3 w-28 rounded-pill" />
                  </span>
                ) : null}
              </div>
            ))}
        {action ? (
          <Bone
            className={clsx("w-full rounded-card", boxed ? "h-11" : "h-12")}
          />
        ) : null}
      </div>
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
  const t = useT();
  return (
    <div
      role="alert"
      className="flex flex-1 flex-col items-center justify-center gap-2 px-6 py-16 text-center"
    >
      {/* under 744 the phone's error as it was (C87: phones keep their
          layouts); from 744 the app's state: the 60 px disc and a small button */}
      <span className="mb-2 grid size-16 place-items-center rounded-pill bg-text/5 text-error md:mb-1 md:size-[60px] md:bg-raised">
        <CircleAlert size={24} aria-hidden className="size-7 md:size-6" />
      </span>
      <p className="font-display text-body-lg font-semibold text-text md:font-bold">
        {title}
      </p>
      <p className="max-w-80 text-body text-text-2">
        {t("Check your connection and try again.")}
      </p>
      <Button size="sm" className="mt-2" onClick={onRetry}>
        {t("Try Again")}
      </Button>
      {extra}
    </div>
  );
}
