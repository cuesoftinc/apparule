"use client";

// Centred dialog card of the creators (Figma "Story Creator", "New Reel",
// "Posting", "Publishing", "Not Accepted"): a header with the title and a
// close control over a body. 544 wide from 744 px, 16 px off the edges below.
// Radix dialog supplies the focus trap and ARIA.
import * as RadixDialog from "@radix-ui/react-dialog";
import clsx from "clsx";
import { X } from "@/components/icons";
import { useRef, type ReactNode } from "react";
import { N_ } from "@/i18n/marker";

export interface CreatorDialogProps {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  title: string;
  children: ReactNode;
  /** Label for the close control; the posting dialogs say "Close" too. */
  closeLabel?: string;
  testId?: string;
  /** Busy dialogs say so to assistive tech. */
  busy?: boolean;
  /** The body scrolls inside the card when the card outgrows the screen. */
  className?: string;
  /** Stacked over another dialog (the look picker): sits one layer higher. */
  raised?: boolean;
  /** Width from 744 px: 544 for the creators, 480 for the outfit dialogs. */
  width?: "md" | "sm";
  /** A phone shows it as the whole screen, not a card (the creator's first step). */
  fullOnPhone?: boolean;
}

export function CreatorDialog({
  open,
  onOpenChange,
  title,
  children,
  closeLabel = N_("Close"),
  testId,
  busy,
  className,
  raised,
  width = "md",
  fullOnPhone = false,
}: CreatorDialogProps) {
  const returnFocus = useRef<HTMLElement | null>(null);
  return (
    <RadixDialog.Root open={open} onOpenChange={onOpenChange}>
      <RadixDialog.Portal>
        <RadixDialog.Overlay
          className={clsx(
            "fixed inset-0 bg-black/50",
            raised ? "z-[45]" : "z-40",
          )}
        />
        <RadixDialog.Content
          aria-describedby={undefined}
          aria-busy={busy || undefined}
          data-testid={testId}
          onOpenAutoFocus={() => {
            returnFocus.current =
              document.activeElement instanceof HTMLElement
                ? document.activeElement
                : null;
          }}
          onCloseAutoFocus={(event) => {
            event.preventDefault();
            const opener = returnFocus.current;
            returnFocus.current = null;
            if (opener?.isConnected) opener.focus();
          }}
          className={clsx(
            "fixed start-[calc(50%+var(--rail-half))] top-1/2 flex max-h-[calc(100dvh-32px)] w-[calc(100vw-32px)] -translate-x-1/2 rtl:translate-x-1/2 -translate-y-1/2 flex-col overflow-hidden rounded-2xl bg-bg-elev shadow-lg outline-none",
            width === "md" ? "md:w-[544px]" : "md:w-[480px]",
            raised ? "z-[50]" : "z-40",
            fullOnPhone &&
              "max-md:inset-0 max-md:h-dvh max-md:max-h-none max-md:w-screen max-md:translate-x-0 max-md:translate-y-0 max-md:rounded-none max-md:rtl:translate-x-0",
            className,
          )}
        >
          <header className="flex h-[62px] shrink-0 items-center gap-3 border-b border-border ps-4 pe-2">
            <RadixDialog.Title className="flex-1 truncate font-display text-body-lg font-bold text-text">
              {title}
            </RadixDialog.Title>
            <RadixDialog.Close
              aria-label={closeLabel}
              className="grid size-11 shrink-0 cursor-pointer place-items-center rounded-pill text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
            >
              <X size={24} aria-hidden />
            </RadixDialog.Close>
          </header>
          <div
            className={clsx(
              "min-h-0 flex-1 overflow-y-auto",
              fullOnPhone &&
                "max-md:flex max-md:flex-col max-md:justify-center",
            )}
          >
            {children}
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
