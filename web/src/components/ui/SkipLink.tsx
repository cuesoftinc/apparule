// SkipLink: first focusable on every route; visually hidden until keyboard
// focus; the pill appearing on :focus IS the focus indication. Utility
// names only, no product-specific tokens.
"use client";

import React from "react";
import { useT } from "@/i18n/I18nProvider";

const SkipLink: React.FC = () => {
  const t = useT();
  return (
    <a
      href="#main"
      className="sr-only focus:not-sr-only focus:fixed focus:start-4 focus:top-4 focus:z-50 focus:block focus:rounded-md focus:border focus:border-border focus:bg-bg-elev focus:px-4 focus:py-2 focus:text-caption focus:font-medium focus:text-text"
    >
      {t("Skip to content")}
    </a>
  );
};

export default SkipLink;
