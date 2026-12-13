"use client";

// Appearance (B7): System, Light or Dark, kept on the device. Radio rows
// with arrow-key movement; no native radio.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Pressable } from "@/components/ui/Pressable";
import { useRef } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { type ThemePreference, useTheme } from "@/design/ThemeProvider";
import { ENDONYMS, LOCALES, negotiate, type Locale } from "@/i18n/config";
import { accountRepo } from "@/models/repositories/account-repo";
import { useI18n } from "@/i18n/I18nProvider";
import { SETTINGS_HOME } from "./settings-nav";
import { N_ } from "@/i18n/marker";

const OPTIONS: { value: ThemePreference; title: string; detail?: string }[] = [
  { value: "system", title: N_("System"), detail: "webMatchDevice" },
  { value: "light", title: N_("Light") },
  { value: "dark", title: N_("Dark") },
];

/** A radio row: a ring, a title and an optional line under it. */
function ChoiceRow({
  checked,
  title,
  detail,
  onSelect,
  innerRef,
  onKeyDown,
  tabIndex,
}: {
  checked: boolean;
  title: string;
  detail?: string;
  onSelect: () => void;
  innerRef?: (el: HTMLButtonElement | null) => void;
  onKeyDown?: (e: React.KeyboardEvent<HTMLButtonElement>) => void;
  tabIndex?: number;
}) {
  return (
    <Pressable
      ref={innerRef}
      type="button"
      role="radio"
      aria-checked={checked}
      tabIndex={tabIndex}
      onClick={onSelect}
      onKeyDown={onKeyDown}
      className={clsx(
        "flex min-h-14 w-full cursor-pointer items-center gap-3 border-b border-border px-3 py-2 text-start",
        "transition-colors duration-120 ease-standard hover:bg-text/5 active:bg-text/10 motion-reduce:transition-none",
      )}
    >
      <span
        aria-hidden
        className={clsx(
          "grid size-5 shrink-0 place-items-center rounded-pill border-2",
          checked ? "border-accent-start" : "border-text-2/50",
        )}
      >
        {checked ? (
          <span className="size-2.5 rounded-pill bg-accent-start" />
        ) : null}
      </span>
      <span className="flex flex-col">
        <span className="text-body-lg text-text">{title}</span>
        {detail ? (
          <span className="text-caption text-text-2">{detail}</span>
        ) : null}
      </span>
    </Pressable>
  );
}

export function AppearancePane() {
  const { preference, setPreference } = useTheme();
  const { t, picked, setLocale } = useI18n();
  // The pick is kept in this browser and saved on the account, so what the server writes is in the same language.
  const chooseLanguage = (code: Locale | null) => {
    setLocale(code);
    void accountRepo
      .setLanguage(code ?? negotiate(navigator.languages))
      .catch(() => undefined);
  };
  const router = useRouter();
  const refs = useRef<(HTMLButtonElement | null)[]>([]);

  const move = (from: number, step: number) => {
    const next = (from + step + OPTIONS.length) % OPTIONS.length;
    setPreference(OPTIONS[next].value);
    refs.current[next]?.focus();
  };

  return (
    <section
      aria-label={t("Appearance")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="appearance-pane"
    >
      <PageHeader
        title={t("Appearance")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      <div
        role="radiogroup"
        aria-label={t("webThemeSection")}
        className="flex flex-col px-page pt-2"
      >
        {OPTIONS.map((option, index) => (
          <ChoiceRow
            key={option.value}
            innerRef={(el) => {
              refs.current[index] = el;
            }}
            checked={preference === option.value}
            tabIndex={preference === option.value ? 0 : -1}
            title={t(option.title)}
            detail={option.detail ? t(option.detail) : undefined}
            onSelect={() => setPreference(option.value)}
            onKeyDown={(e) => {
              const forward = e.key === "ArrowDown" || e.key === "ArrowRight";
              const back = e.key === "ArrowUp" || e.key === "ArrowLeft";
              if (forward || back) {
                e.preventDefault();
                move(index, forward ? 1 : -1);
              }
            }}
          />
        ))}
      </div>
      <div
        role="radiogroup"
        aria-label={t("webLanguageSection")}
        data-testid="language-group"
        className="flex flex-col px-page pt-6"
      >
        <h3 className="pb-1 text-caption font-semibold text-text-2">
          {t("webLanguageSection")}
        </h3>
        <ChoiceRow
          checked={picked === null}
          title={t("webLanguageDevice")}
          onSelect={() => chooseLanguage(null)}
        />
        {LOCALES.map((code: Locale) => (
          <ChoiceRow
            key={code}
            checked={picked === code}
            title={ENDONYMS[code]}
            onSelect={() => chooseLanguage(code)}
          />
        ))}
      </div>
    </section>
  );
}
