"use client";

// The 3D body's look: hairstyle, hair (or head wrap) colour and skin tone. Each choice is saved on the profile and the body is built again.
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { useEffect, useRef } from "react";
import { Chip } from "@/components/ui/Chip";
import type { BodyLook, BodyLookInput } from "@/models/entities/body-model";
import {
  HAIR_COLOURS,
  HAIR_STYLES,
  SKIN_TONES,
  WRAP_COLOURS,
  isWrap,
  type Swatch,
} from "./bodyLook";
import { useT } from "@/i18n/I18nProvider";

export interface BodyLookPickerProps {
  look: BodyLook;
  onChange: (change: BodyLookInput) => void;
  /** The body is being built again after a choice. */
  busy?: boolean;
  className?: string;
}

const SWATCH =
  "grid size-9 cursor-pointer place-items-center rounded-pill border border-border transition-[box-shadow,transform] duration-120 ease-standard hover:scale-105 active:scale-95 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none motion-reduce:hover:scale-100";

function Swatches({
  label,
  items,
  value,
  onPick,
}: {
  label: string;
  items: Swatch[];
  value: string;
  onPick: (id: string) => void;
}) {
  return (
    <div role="group" aria-label={label} className="flex flex-wrap gap-2">
      {items.map((s) => (
        <Pressable
          key={s.id}
          type="button"
          aria-label={s.label}
          aria-pressed={value === s.id}
          title={s.label}
          onClick={() => onPick(s.id)}
          className={clsx(
            SWATCH,
            value === s.id && "ring-2 ring-accent ring-offset-2",
            "ring-offset-bg-elev",
          )}
          style={{ backgroundColor: s.colour }}
        />
      ))}
    </div>
  );
}

export function BodyLookPicker({
  look,
  onChange,
  busy = false,
  className,
}: BodyLookPickerProps) {
  const t = useT();
  const wrap = isWrap(look.hair);
  const ref = useRef<HTMLElement>(null);
  // A link to #body-look or #skin-tone lands here: the section mounts after the page, so the browser's own jump misses it.
  useEffect(() => {
    const hash = window.location.hash;
    if (hash === "#body-look") {
      ref.current?.scrollIntoView({ block: "start" });
    } else if (hash === "#skin-tone") {
      document.getElementById("skin-tone")?.scrollIntoView({ block: "center" });
    }
  }, []);
  return (
    <section
      ref={ref}
      id="body-look"
      aria-label={t("Your body's look")}
      aria-busy={busy}
      data-testid="body-look"
      className={clsx("flex scroll-mt-20 flex-col gap-4", className)}
    >
      <div className="flex flex-col gap-2">
        <h3 className="text-caption font-semibold text-text-2">
          {t("Hairstyle")}
        </h3>
        <div
          role="group"
          aria-label={t("Hairstyle")}
          className="flex flex-wrap gap-2"
        >
          {HAIR_STYLES.map((h) => (
            <Chip
              key={h.id}
              label={h.label}
              kind={look.hair === h.id ? "selected" : "default"}
              onClick={() => onChange({ hair: h.id })}
            />
          ))}
        </div>
      </div>
      {look.hair === "bald" ? null : (
        <div className="flex flex-col gap-2">
          <h3 className="text-caption font-semibold text-text-2">
            {wrap ? t("Fabric") : t("Hair Colour")}
          </h3>
          <Swatches
            label={wrap ? t("Fabric") : t("Hair colour")}
            items={wrap ? WRAP_COLOURS : HAIR_COLOURS}
            value={look.hair_colour}
            onPick={(id) => onChange({ hair_colour: id })}
          />
        </div>
      )}
      <div id="skin-tone" className="flex flex-col gap-2">
        <h3 className="text-caption font-semibold text-text-2">
          {t("Skin Tone")}
        </h3>
        {look.skin_tone_chosen ? null : (
          <p className="text-caption text-text-2" data-testid="skin-ask">
            {t("Pick the tone closest to yours, so your body looks like you.")}
          </p>
        )}
        <Swatches
          label={t("Skin tone")}
          items={SKIN_TONES}
          value={look.skin_tone_chosen ? look.skin_tone : ""}
          onPick={(id) => onChange({ skin_tone: id })}
        />
      </div>
      <p
        role="status"
        className="min-h-4 text-micro text-text-2"
        data-testid="body-look-status"
      >
        {busy ? t("Building your body…") : ""}
      </p>
    </section>
  );
}
