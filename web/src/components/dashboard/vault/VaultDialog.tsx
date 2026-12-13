"use client";

// Figma file A, Web pages 07: the vault's dialogs are centred cards at every
// width, a title row with a hairline under it and a close control (or a back
// arrow on the stepped height card). Radix supplies the focus trap and ARIA.
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { ChevronLeft, X } from "@/components/icons";
import { useRef, type ReactNode } from "react";
import { useT } from "@/i18n/I18nProvider";

/** A 36 px round icon control with pointer, hover, pressed and focus states. */
export const ICON_BUTTON =
  "grid size-9 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-border/40 active:bg-border/70 motion-reduce:transition-none";

export type VaultDialogSize = "sm" | "report" | "md" | "lg";

const WIDTH: Record<VaultDialogSize, string> = {
  sm: "w-[min(480px,calc(100vw-32px))]",
  report: "w-[min(520px,calc(100vw-32px))]",
  md: "w-[min(560px,calc(100vw-32px))]",
  lg: "w-[min(640px,calc(100vw-32px))]",
};

/** The same widths from 744, for a dialog that is the whole screen on a phone. */
const WIDTH_FROM_MD: Record<VaultDialogSize, string> = {
  sm: "md:w-[min(480px,calc(100vw-32px))]",
  report: "md:w-[min(520px,calc(100vw-32px))]",
  md: "md:w-[min(560px,calc(100vw-32px))]",
  lg: "md:w-[min(640px,calc(100vw-32px))]",
};

export interface VaultDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  size?: VaultDialogSize;
  /** A form with a foot: under 744 the card is the whole screen. */
  fullOnPhone?: boolean;
  /** Stepped cards swap the title row for a back arrow and a centred title. */
  onBack?: () => void;
  children: ReactNode;
  testId?: string;
}

export function VaultDialog({
  open,
  onOpenChange,
  title,
  size = "md",
  fullOnPhone = false,
  onBack,
  children,
  testId,
}: VaultDialogProps) {
  const t = useT();
  const returnFocusRef = useRef<HTMLElement | null>(null);
  return (
    <RadixDialog.Root open={open} onOpenChange={onOpenChange}>
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-40 bg-scrim/40 motion-reduce:animate-none" />
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid={testId}
          onOpenAutoFocus={() => {
            returnFocusRef.current =
              document.activeElement instanceof HTMLElement
                ? document.activeElement
                : null;
          }}
          onCloseAutoFocus={(event) => {
            event.preventDefault();
            const opener = returnFocusRef.current;
            returnFocusRef.current = null;
            if (opener?.isConnected) opener.focus();
          }}
          className={clsx(
            "fixed z-40 flex flex-col overflow-hidden bg-bg-elev",
            fullOnPhone
              ? [
                  "inset-0 h-dvh w-full",
                  "md:inset-auto md:start-[calc(50%+var(--rail-half))] md:top-1/2 md:h-auto md:max-h-[calc(100dvh-32px)] md:-translate-x-1/2 md:rtl:translate-x-1/2 md:-translate-y-1/2 md:rounded-3xl md:shadow-lg",
                  WIDTH_FROM_MD[size],
                ]
              : [
                  "start-[calc(50%+var(--rail-half))] top-1/2 max-h-[calc(100dvh-32px)] -translate-x-1/2 rtl:translate-x-1/2 -translate-y-1/2 rounded-3xl shadow-lg",
                  WIDTH[size],
                ],
          )}
        >
          {onBack ? (
            <header className="flex items-center gap-3 px-page pt-4">
              <Pressable
                type="button"
                onClick={onBack}
                aria-label={t("Back")}
                className={clsx(ICON_BUTTON, "-ms-1")}
              >
                <ChevronLeft size={24} aria-hidden />
              </Pressable>
              <RadixDialog.Title className="flex-1 pe-9 text-center text-body-lg font-semibold text-text">
                {title}
              </RadixDialog.Title>
            </header>
          ) : (
            <header
              className={clsx(
                "flex items-center gap-3 border-b border-border px-page py-3 ps-4",
                fullOnPhone &&
                  "max-md:pt-[max(0.75rem,env(safe-area-inset-top))]",
              )}
            >
              <RadixDialog.Title className="flex-1 truncate text-body-lg font-semibold text-text">
                {title}
              </RadixDialog.Title>
              <RadixDialog.Close
                aria-label={t("Close")}
                className={ICON_BUTTON}
              >
                <X size={24} aria-hidden />
              </RadixDialog.Close>
            </header>
          )}
          <div
            className={clsx("overflow-y-auto", fullOnPhone && "min-h-0 flex-1")}
          >
            {children}
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
