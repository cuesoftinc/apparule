"use client";

// Portfolio viewer: a portfolio picture full screen with its title, Close,
// Escape and Previous or Next (arrow keys too) across the portfolio.
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import Image from "next/image";
import { ChevronLeft, ChevronRight, X } from "@/components/icons";
import { useEffect, useState } from "react";
import type { PortfolioItem } from "@/models/entities/modelling";
import { useT } from "@/i18n/I18nProvider";

const ROUND =
  "grid size-11 cursor-pointer place-items-center rounded-pill bg-black/55 text-white transition-colors duration-120 ease-standard hover:bg-black/70 active:bg-black/80 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent disabled:cursor-not-allowed disabled:opacity-40 motion-reduce:transition-none";

export function PortfolioViewer({
  items,
  index,
  onIndexChange,
  onClose,
}: {
  items: PortfolioItem[];
  /** The picture on show; null closes the viewer. */
  index: number | null;
  onIndexChange: (index: number) => void;
  onClose: () => void;
}) {
  const t = useT();
  const open = index !== null && items.length > 0;
  const [last, setLast] = useState(0);
  const [seen, setSeen] = useState(index);
  if (index !== seen) {
    setSeen(index);
    if (index !== null) setLast(index);
  }
  const at = Math.min(index ?? last, Math.max(items.length - 1, 0));
  const item = items[at];

  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "ArrowLeft" && at > 0) onIndexChange(at - 1);
      if (event.key === "ArrowRight" && at < items.length - 1) {
        onIndexChange(at + 1);
      }
    };
    window.addEventListener("keydown", onKey);
    return () => window.removeEventListener("keydown", onKey);
  }, [open, at, items.length, onIndexChange]);

  return (
    <RadixDialog.Root open={open} onOpenChange={(next) => !next && onClose()}>
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-50 bg-black/90 motion-reduce:animate-none" />
        <RadixDialog.Content
          aria-describedby={undefined}
          data-testid="portfolio-viewer"
          className="fixed inset-0 z-50 flex flex-col outline-none"
        >
          <RadixDialog.Title className="sr-only">
            {item?.title ?? t("Portfolio")}
          </RadixDialog.Title>
          <div className="relative min-h-0 flex-1">
            {item?.media_url ? (
              <Image
                key={item.id}
                src={item.media_url}
                alt={item.title}
                fill
                sizes="100vw"
                className="object-contain"
                data-testid="portfolio-viewer-picture"
              />
            ) : null}
          </div>
          <div className="absolute inset-x-0 top-0 flex items-center gap-3 p-4 text-white">
            <p className="min-w-0 flex-1 truncate font-display text-body-lg font-bold">
              {item?.title}
            </p>
            <span className="tnum text-caption" data-testid="viewer-count">
              {at + 1} {t("of")} {items.length}
            </span>
            <RadixDialog.Close aria-label={t("Close")} className={ROUND}>
              <X size={22} aria-hidden />
            </RadixDialog.Close>
          </div>
          <div className="pointer-events-none absolute inset-y-0 inset-x-0 flex items-center justify-between px-3">
            <Pressable
              type="button"
              aria-label={t("Previous picture")}
              disabled={at === 0}
              onClick={() => onIndexChange(at - 1)}
              className={`pointer-events-auto ${ROUND}`}
            >
              <ChevronLeft size={24} aria-hidden />
            </Pressable>
            <Pressable
              type="button"
              aria-label={t("Next picture")}
              disabled={at >= items.length - 1}
              onClick={() => onIndexChange(at + 1)}
              className={`pointer-events-auto ${ROUND}`}
            >
              <ChevronRight size={24} aria-hidden />
            </Pressable>
          </div>
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
