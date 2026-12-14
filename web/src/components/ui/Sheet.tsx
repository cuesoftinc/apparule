"use client";

// Sheet — design.md §3/§8.2: bottom sheet mobile / centered modal desktop ·
// with/without stepper header. All secondary flows live in sheets. Radix
// dialog supplies focus trap/ARIA; visuals are token-built. On <md screens
// the panel docks to the bottom; ≥md it centers (desktop modal) in the
// dimmed room beside the nav rail (--rail-half, globals.css).
import { IconButton } from "./IconButton";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { ChevronLeft, X } from "@/components/icons";
import { useRef, type ReactNode } from "react";
import { useT } from "@/i18n/I18nProvider";
import { iconButtonClass } from "./IconButton";

export interface SheetStepper {
  steps: string[];
  /** Caption lead ("New Request · 1 of 3"); defaults to "Step". */
  label?: string;
  /** 0-based current step; progress bar fills with 300ms ease (MI-10). */
  current: number;
}

export type SheetSize =
  | "default"
  | "wide"
  | "narrow"
  | "report"
  | "lg"
  | "compact"
  | "filters"
  | "menu"
  | "post";

export interface SheetProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  /** Centred card at every width (Figma request dialogs), not a phone sheet. */
  centered?: boolean;
  /** Left-aligned title with a back chevron before it (stepper steps 2+). */
  onBack?: () => void;
  /** Optional MI-10 stepper header (Measurements → Notes/Budget → Review). */
  stepper?: SheetStepper;
  /**
   * Desktop width: `default` is the 480px secondary-flow modal; `wide` is
   * the two-column post-detail modal (B2's IG desktop pattern) — a real
   * width, not a max-width, because same-property Tailwind utilities
   * resolve by stylesheet order (layout canon), so callers must never
   * try to out-class the base `md:w-*`. `compact` is a centred 408px card
   * with 16px edges (the followers and following dialog); it centres at
   * every width. `filters` is the 520px Filters card with 16px edges.
   */
  size?: SheetSize;
  /** Under 744 the centred card is the whole screen (a form with a foot). */
  fullOnPhone?: boolean;
  /** From 744 the card keeps one height whatever its content, which scrolls. */
  fixedHeight?: boolean;
  /** Held under the scrolling content in its own row. */
  footer?: ReactNode;
  /** The body draws its own insets (a card with rows that bleed to its edges). */
  bare?: boolean;
  testId?: string;
  /** Read off the dialog as `data-mode` (a dialog that changes what it is, as New Message becomes New Group). */
  dataMode?: string;
  /** Stacked over another dialog: one layer higher. */
  raised?: boolean;
  /** A running job: assistive tech hears the dialog is busy. */
  busy?: boolean;
  /** Close control label when the screen words it differently. */
  closeLabel?: string;
  /** No header row: the title is read aloud only (the post dialog draws its own close). */
  headless?: boolean;
  /** Drawn in the dialog layer beside the card (a reaction bar over a message); `menu` size only. */
  aside?: ReactNode;
  /** Classes for the scrolling body. */
  bodyClassName?: string;
  children: ReactNode;
  className?: string;
}

// Wide clamps to the viewport (floating-layer canon) below its 896px
// (max-w-4xl-equivalent) desktop width.
const SIZE_CLASSES: Record<SheetSize, string> = {
  default: "md:w-[480px]",
  narrow: "md:w-[480px]",
  report: "md:w-[520px]",
  lg: "md:w-[640px]",
  wide: "md:w-[min(56rem,calc(100vw-4rem))]",
  compact: "md:w-[408px]",
  filters: "md:w-[520px]",
  menu: "md:w-[340px]",
  post: "md:w-[min(1080px,calc(100vw-136px))] lg:h-[min(780px,calc(100vh-88px))] lg:max-h-none",
};

// A card that centres without a transform, so a fixed `aside` inside the
// dialog is placed against the viewport.
const MENU_CARD =
  "inset-y-0 my-auto h-fit start-[calc(50%+var(--rail-half)-min(170px,50vw-16px))] w-[min(340px,calc(100vw-32px))] rounded-card shadow-lg";

export function Sheet({
  open,
  onOpenChange,
  title,
  centered = false,
  onBack,
  stepper,
  size = "default",
  fullOnPhone = false,
  fixedHeight = false,
  footer,
  bare = false,
  testId,
  dataMode,
  raised = false,
  busy,
  closeLabel,
  headless = false,
  aside,
  bodyClassName,
  children,
  className,
}: SheetProps) {
  const t = useT();
  // Sheets are controlled dialogs with no RadixDialog.Trigger, so Radix's
  // default close autofocus targets a null triggerRef and focus falls to
  // <body> (2026-07-21 a11y audit). Capture the opener ourselves —
  // onOpenAutoFocus fires before Radix moves focus into the panel — and
  // send focus back on close.
  const returnFocusRef = useRef<HTMLElement | null>(null);
  const compact = size === "compact";
  const card = centered || compact;
  const fullPhone = card && fullOnPhone;
  return (
    <RadixDialog.Root open={open} onOpenChange={onOpenChange}>
      <RadixDialog.Portal>
        <RadixDialog.Overlay
          className={clsx(
            "fixed inset-0 motion-reduce:animate-none",
            raised ? "z-[45]" : "z-40",
            compact ? "bg-black/[0.36]" : "bg-black/50",
          )}
        />
        <RadixDialog.Content
          aria-modal="true"
          aria-describedby={undefined}
          aria-busy={busy || undefined}
          data-testid={testId}
          data-mode={dataMode}
          onOpenAutoFocus={() => {
            returnFocusRef.current =
              document.activeElement instanceof HTMLElement
                ? document.activeElement
                : null;
          }}
          onCloseAutoFocus={(event) => {
            // preventDefault also skips Radix's own (null-trigger) handler.
            event.preventDefault();
            const opener = returnFocusRef.current;
            returnFocusRef.current = null;
            if (opener?.isConnected) opener.focus();
          }}
          className={clsx(
            // z-40 sheet/modal layer; bottom sheet <md, centered modal ≥md
            "fixed flex flex-col overflow-hidden bg-bg-elev",
            raised ? "z-50" : "z-40",
            fullPhone ? "md:max-h-[85vh]" : "max-h-[85vh]",
            card && !fullPhone && fixedHeight && "md:h-[min(44rem,85vh)]",
            fullPhone
              ? [
                  "inset-0 h-dvh w-full",
                  "md:inset-auto md:start-[calc(50%+var(--rail-half))] md:top-1/2 md:-translate-x-1/2 md:rtl:translate-x-1/2 md:-translate-y-1/2 md:rounded-card md:shadow-lg",
                  fixedHeight ? "md:h-[min(44rem,85vh)]" : "md:h-auto",
                  size === "narrow" ||
                  size === "report" ||
                  size === "lg" ||
                  size === "post"
                    ? SIZE_CLASSES[size]
                    : "md:w-[560px]",
                ]
              : size === "menu"
                ? MENU_CARD
                : card
                  ? [
                      "start-[calc(50%+var(--rail-half))] top-1/2 -translate-x-1/2 rtl:translate-x-1/2 -translate-y-1/2",
                      compact
                        ? "w-[calc(100vw-32px)] rounded-2xl shadow-[0_4px_20px_rgba(14,18,32,0.14)] md:w-[420px]"
                        : size === "filters"
                          ? "w-[calc(100vw-32px)] rounded-card shadow-lg md:w-[520px]"
                          : "w-[calc(100vw-48px)] rounded-card shadow-lg",
                      size === "narrow" || size === "report" || size === "lg"
                        ? SIZE_CLASSES[size]
                        : !compact && size !== "filters" && "md:w-[560px]",
                    ]
                  : [
                      "w-full inset-x-0 bottom-0 rounded-t-card shadow-[0_-4px_8px_rgba(0,0,0,0.2)]",
                      "md:inset-x-auto md:bottom-auto md:start-[calc(50%+var(--rail-half))] md:top-1/2 md:-translate-x-1/2 md:rtl:translate-x-1/2 md:-translate-y-1/2 md:rounded-card md:shadow-lg",
                      SIZE_CLASSES[size],
                    ],
            className,
          )}
        >
          {aside}
          {/* Figma master (50:296): mobile grabber, centered 16px title */}
          {card || headless ? null : (
            <div className="flex justify-center pt-2 md:hidden" aria-hidden>
              <span className="h-1 w-9 rounded-xs bg-border" />
            </div>
          )}
          {headless ? (
            <RadixDialog.Title className="sr-only">{title}</RadixDialog.Title>
          ) : (
            <header
              className={clsx(
                "flex items-center",
                compact ? "h-16 gap-2 ps-4 pe-3" : "gap-3 py-3",
                card ? "border-b border-border" : "px-4",
                card && !compact && "px-5",
                fullPhone &&
                  "max-md:pt-[max(0.75rem,env(safe-area-inset-top))]",
              )}
            >
              {onBack ? (
                <IconButton
                  size="sm"
                  type="button"
                  aria-label={t("Back")}
                  onClick={onBack}
                  className="shrink-0"
                >
                  <ChevronLeft size={24} />
                </IconButton>
              ) : card ? null : (
                <span className="size-9 shrink-0" aria-hidden />
              )}
              <RadixDialog.Title
                className={clsx(
                  "flex-1 font-display font-bold text-text",
                  compact
                    ? "truncate text-body-lg leading-[22px]"
                    : "text-body-lg",
                  card ? "text-start" : "text-center",
                )}
              >
                {title}
              </RadixDialog.Title>
              <RadixDialog.Close
                aria-label={closeLabel ?? t("Close")}
                className={iconButtonClass(compact ? "md" : "sm")}
              >
                <X size={24} />
              </RadixDialog.Close>
            </header>
          )}
          {stepper ? <StepperHeader stepper={stepper} /> : null}
          <div
            className={clsx(
              "min-h-0 flex-1 overflow-y-auto",
              bodyClassName,
              card ? (compact || bare ? "" : "px-5 pb-5 pt-1") : "p-4",
            )}
          >
            {children}
          </div>
          {footer ? (
            <div className="shrink-0 border-t border-border bg-bg-elev px-5 pb-[max(1rem,env(safe-area-inset-bottom))] pt-3">
              {footer}
            </div>
          ) : null}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}

// Figma master (50:256): a full-bleed 4px progress track under the header
// and a centered "Step n of N · Label" caption.
function StepperHeader({ stepper }: { stepper: SheetStepper }) {
  const t = useT();
  const total = stepper.steps.length;
  return (
    <div data-testid="sheet-stepper" className="px-5 pt-2">
      <div className="flex gap-2" aria-hidden>
        {stepper.steps.map((name, i) => (
          <span
            key={name}
            className="h-0.5 flex-1 overflow-hidden rounded-pill bg-border"
          >
            <span
              className={clsx(
                "block h-full bg-accent transition-[width] duration-300 ease-standard motion-reduce:transition-none",
                i <= stepper.current ? "w-full" : "w-0",
              )}
            />
          </span>
        ))}
      </div>
      <p aria-current="step" className="pt-3 text-body text-text-2">
        {stepper.label ?? t("Step")} · {stepper.current + 1} {t("of")} {total}
        <span className="sr-only"> · {stepper.steps[stepper.current]}</span>
      </p>
    </div>
  );
}
