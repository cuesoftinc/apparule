"use client";

// The footer's language control: the designed Select with the one language the
// site ships, so no native <select> sits on a marketing page.
import { useState } from "react";
import { Select } from "./Select";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const LANGUAGES = [{ value: "en", label: N_("English") }];

export function LanguageSelect() {
  const t = useT();
  const [language, setLanguage] = useState("en");
  return (
    <Select
      aria-label={t("Language")}
      size="compact"
      options={LANGUAGES}
      value={language}
      onValueChange={setLanguage}
    />
  );
}
