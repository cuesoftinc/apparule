"use client";

// Cover Picker (Figma "Reel Creator · Details"): four frames of the clip and
// an upload tile. The chosen frame carries a violet check.
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Check, Plus } from "@/components/icons";
import { useRef } from "react";
import { useT } from "@/i18n/I18nProvider";

export function CoverPicker({
  frames,
  selected,
  uploaded,
  onSelect,
  onUpload,
}: {
  frames: string[];
  selected: number;
  /** An uploaded cover takes the place of the chosen frame. */
  uploaded: string | null;
  onSelect: (index: number) => void;
  onUpload: (file: File) => void;
}) {
  const t = useT();
  const input = useRef<HTMLInputElement>(null);
  const tiles = uploaded ? [uploaded, ...frames.slice(1)] : frames;
  return (
    <div data-testid="cover-picker" className="flex flex-col gap-2">
      <div className="flex items-baseline justify-between">
        <span id="cover-label" className="text-micro font-semibold text-text">
          {t("Cover")}
        </span>
        <span className="text-micro text-text-2">
          {t("Pick a frame or upload")}
        </span>
      </div>
      <div
        role="radiogroup"
        aria-labelledby="cover-label"
        className="flex gap-2"
      >
        {tiles.slice(0, 4).map((url, index) => (
          <Pressable
            key={`${index}-${url}`}
            type="button"
            role="radio"
            aria-checked={selected === index}
            aria-label={t("Cover {number}", { number: index + 1 })}
            onClick={() => onSelect(index)}
            className={clsx(
              "relative aspect-[62/86] w-[62px] min-w-0 cursor-pointer overflow-hidden rounded-lg bg-raised transition-shadow duration-120 ease-standard motion-reduce:transition-none",
              "hover:shadow-[0_0_0_2px_var(--ap-line-strong)]",
              selected === index && "ring-2 ring-accent",
            )}
          >
            {/* eslint-disable-next-line @next/next/no-img-element -- local blob frames */}
            <img
              data-image-size="local"
              src={url}
              alt=""
              className="size-full object-cover"
            />
            {selected === index ? (
              <span
                aria-hidden
                className="absolute bottom-1 end-1 grid size-[18px] place-items-center rounded-pill bg-accent text-on-accent"
              >
                <Check size={11} />
              </span>
            ) : null}
          </Pressable>
        ))}
        <Pressable
          type="button"
          aria-label={t("Upload a cover")}
          onClick={() => input.current?.click()}
          className="grid aspect-[62/86] w-[62px] min-w-0 cursor-pointer place-items-center rounded-lg border border-dashed border-line-strong text-text-2 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
        >
          <Plus size={20} aria-hidden />
        </Pressable>
        <FileInput
          ref={input}
          accept="image/jpeg,image/png,image/webp"
          hidden
          data-testid="cover-input"
          onChange={(event) => {
            const file = event.target.files?.[0];
            if (file) onUpload(file);
            event.target.value = "";
          }}
        />
      </div>
    </div>
  );
}
