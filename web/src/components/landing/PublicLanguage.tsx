// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
"use client";

import clsx from "clsx";
import { Pressable } from "@/components/ui/Pressable";
import { ENDONYMS, LOCALES } from "@/i18n/config";
import { useI18n } from "@/i18n/I18nProvider";
import { FOCUS, INK, MOTION, ty } from "./landing-type";

// The language of a public page: the five languages, each written in itself,
// the same pick the dashboard's Appearance keeps. Sits above the footer.
export function PublicLanguage() {
  const { t, locale, setLocale } = useI18n();
  return (
    <nav
      aria-label={t("webLanguageSection")}
      data-testid="public-language"
      className="border-t border-ln-line bg-ln-ground"
    >
      <ul className="mx-auto flex w-full max-w-[1264px] flex-wrap items-center gap-x-1 gap-y-1 px-4 py-3 min-[744px]:px-8">
        {LOCALES.map((code) => (
          <li key={code}>
            <Pressable
              lang={code}
              aria-pressed={locale === code}
              onClick={() => setLocale(code)}
              className={clsx(
                ty("bodyStrong", locale === code ? INK.accent : INK.text2),
                "inline-flex min-h-11 items-center rounded-lg px-3",
                MOTION,
                FOCUS,
                "hover:bg-ln-accent-tint active:bg-ln-line",
              )}
            >
              {ENDONYMS[code]}
            </Pressable>
          </li>
        ))}
      </ul>
    </nav>
  );
}
