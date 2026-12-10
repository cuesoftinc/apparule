"use client";

// Photo lightbox: the photos of one message full screen, one at a time, with
// the arrow keys and buttons to move and Escape or the close button to leave.
import { Pressable } from "@/components/ui/Pressable";
import * as RadixDialog from "@radix-ui/react-dialog";
import { ChevronLeft, ChevronRight, X } from "lucide-react";
import { useState } from "react";
import type { MessageAttachment } from "@/models";
import { useT } from "@/i18n/I18nProvider";

export interface PhotoLightboxProps {
  photos: MessageAttachment[];
  /** The photo to open on; null keeps the lightbox closed. */
  index: number | null;
  onClose: () => void;
}

export function PhotoLightbox({ photos, index, onClose }: PhotoLightboxProps) {
  const t = useT();
  const [at, setAt] = useState(index ?? 0);
  const [seen, setSeen] = useState(index);
  if (index !== seen) {
    setSeen(index);
    if (index !== null) setAt(index);
  }
  const photo = photos[at];
  const last = photos.length - 1;

  return (
    <RadixDialog.Root
      open={index !== null}
      onOpenChange={(o) => !o && onClose()}
    >
      <RadixDialog.Portal>
        <RadixDialog.Overlay className="fixed inset-0 z-50 bg-black" />
        <RadixDialog.Content
          aria-describedby={undefined}
          onKeyDown={(e) => {
            if (e.key === "ArrowLeft") setAt((i) => Math.max(0, i - 1));
            if (e.key === "ArrowRight") setAt((i) => Math.min(last, i + 1));
          }}
          className="fixed inset-0 z-50 flex items-center justify-center outline-none"
        >
          <RadixDialog.Title className="sr-only">
            {t("Photo")}
          </RadixDialog.Title>
          {photo ? (
            // eslint-disable-next-line @next/next/no-img-element -- a signed or local preview, shown at its own size
            <img
              data-testid="lightbox-photo"
              src={photo.url}
              alt={t("Photo {number} of {total}", {
                number: at + 1,
                total: photos.length,
              })}
              className="max-h-full max-w-full object-contain"
            />
          ) : null}
          <RadixDialog.Close
            aria-label={t("Close")}
            className="absolute start-3 top-3 grid size-11 place-items-center rounded-pill bg-white/15 text-white transition-colors duration-120 ease-standard hover:bg-white/25 active:bg-white/35 motion-reduce:transition-none"
          >
            <X size={22} aria-hidden />
          </RadixDialog.Close>
          {photos.length > 1 ? (
            <>
              <span
                data-testid="lightbox-count"
                className="absolute start-1/2 top-5 -translate-x-1/2 text-caption text-white"
              >
                {at + 1} {t("of")} {photos.length}
              </span>
              {at > 0 ? (
                <Pressable
                  type="button"
                  aria-label={t("Previous photo")}
                  onClick={() => setAt(at - 1)}
                  className="absolute start-3 top-1/2 grid size-11 -translate-y-1/2 place-items-center rounded-pill bg-white/15 text-white hover:bg-white/25 active:bg-white/35"
                >
                  <ChevronLeft size={22} aria-hidden />
                </Pressable>
              ) : null}
              {at < last ? (
                <Pressable
                  type="button"
                  aria-label={t("Next photo")}
                  onClick={() => setAt(at + 1)}
                  className="absolute end-3 top-1/2 grid size-11 -translate-y-1/2 place-items-center rounded-pill bg-white/15 text-white hover:bg-white/25 active:bg-white/35"
                >
                  <ChevronRight size={22} aria-hidden />
                </Pressable>
              ) : null}
            </>
          ) : null}
        </RadixDialog.Content>
      </RadixDialog.Portal>
    </RadixDialog.Root>
  );
}
