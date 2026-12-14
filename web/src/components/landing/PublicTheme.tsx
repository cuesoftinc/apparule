// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
"use client";

import clsx from "clsx";
import { Pressable } from "@/components/ui/Pressable";
import { type ThemePreference, useTheme } from "@/design/ThemeProvider";
import { useI18n } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { FOCUS, INK, MOTION, ty } from "./landing-type";

const OPTIONS: { value: ThemePreference; label: string }[] = [
  { value: "system", label: N_("System") },
  { value: "light", label: N_("Light") },
  { value: "dark", label: N_("Dark") },
];

// System, Light or Dark for a public page: the same pick the dashboard's
// Appearance keeps on the device. In the footer and the phone menu.
export function PublicTheme({ className }: { className?: string }) {
  const { t } = useI18n();
  const { preference, setPreference } = useTheme();
  return (
    <div
      role="group"
      aria-label={t("webThemeSection")}
      data-testid="public-theme"
      className={clsx("flex flex-wrap items-center gap-1", className)}
    >
      {OPTIONS.map(({ value, label }) => (
        <Pressable
          key={value}
          type="button"
          aria-pressed={preference === value}
          data-theme-choice={value}
          onClick={() => setPreference(value)}
          className={clsx(
            ty("bodyStrong", preference === value ? INK.accent : INK.text2),
            "inline-flex min-h-11 items-center rounded-lg px-3",
            MOTION,
            FOCUS,
            "hover:bg-ln-hover active:bg-ln-pressed",
          )}
        >
          {label}
        </Pressable>
      ))}
    </div>
  );
}
