"use client";

// The footer's language control: the designed Select with the one language the
// site ships, so no native <select> sits on a marketing page.
import { useState } from "react";
import { Select } from "./Select";

const LANGUAGES = [{ value: "en", label: "English" }];

export function LanguageSelect() {
  const [language, setLanguage] = useState("en");
  return (
    <Select
      aria-label="Language"
      size="compact"
      options={LANGUAGES}
      value={language}
      onValueChange={setLanguage}
    />
  );
}
