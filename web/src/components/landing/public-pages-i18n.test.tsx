// The public pages (support, delete-account, child-safety, privacy) speak the five
// languages: every sentence of their copy is in the catalog in each language, a
// page shows the language the visitor picked, and the picker on the page is the
// same pick the dashboard keeps.
import { beforeEach, describe, expect, it } from "vitest";
import { act, configure, screen, waitFor } from "@testing-library/react";
import { render } from "./test-render";
import { I18nProvider } from "@/i18n/I18nProvider";
import { LOCALE_STORAGE_KEY, LOCALES, type Locale } from "@/i18n/config";
import { ENGLISH, keyForEnglish } from "@/i18n/messages";
import ar from "@/i18n/messages/ar.json";
import fr from "@/i18n/messages/fr.json";
import pt from "@/i18n/messages/pt.json";
import sw from "@/i18n/messages/sw.json";
import { ChildSafetyPage } from "./ChildSafetyPage";
import { DeleteAccountPage } from "./DeleteAccountPage";
import { PrivacyPage } from "./PrivacyPage";
import {
  CHILD_SAFETY_PAGE,
  DELETE_PAGE,
  PRIVACY_PAGE,
  SUPPORT_PAGE,
} from "./public-pages-content";
import { SupportPage } from "./SupportPage";
import { LandingPage } from "./LandingPage";
import {
  FOOTER,
  HERO,
  NAV_LINKS,
  SECTION_COPY,
  STEPS,
} from "./landing-content";

// Messages load on demand: under load they take longer than the default second.
configure({ asyncUtilTimeout: 8000 });

const CATALOGS: Record<Exclude<Locale, "en">, Record<string, string>> = {
  fr,
  pt,
  sw,
  ar,
};
/** The words that read the same in a language. */
const SAME: Record<string, string[]> = { fr: ["Contact"] };

/** Every sentence of the pages' copy: the strings that are not an address, an anchor or an id. */
function copy(value: unknown, out: Set<string> = new Set()): Set<string> {
  if (typeof value === "string") {
    if (
      /\p{L}{2,}/u.test(value) &&
      /[A-Z\s]/.test(value) &&
      !/^([/#]|https?:|tel:|mailto:)/.test(value)
    )
      out.add(value);
  } else if (Array.isArray(value)) value.forEach((v) => copy(v, out));
  else if (value && typeof value === "object")
    Object.values(value).forEach((v) => copy(v, out));
  return out;
}

const PAGES = {
  Support: SUPPORT_PAGE,
  "Delete Account": DELETE_PAGE,
  "Child Safety": CHILD_SAFETY_PAGE,
  Privacy: PRIVACY_PAGE,
};

beforeEach(() => {
  window.localStorage.removeItem(LOCALE_STORAGE_KEY);
  document.documentElement.lang = "en";
  document.documentElement.dir = "ltr";
});

describe("the public pages' copy", () => {
  it.each(Object.entries(PAGES))(
    "%s is in the catalog in every language",
    (_, page) => {
      const sentences = [...copy(page)];
      expect(sentences.length).toBeGreaterThan(10);
      for (const english of sentences) {
        const key = keyForEnglish(english);
        expect(key, `no catalog entry for "${english}"`).toBeDefined();
        for (const [code, catalog] of Object.entries(CATALOGS)) {
          const text = catalog[key as string];
          expect(text?.trim(), `${code}: ${english}`).toBeTruthy();
          if (!SAME[code]?.includes(english))
            expect(text, `${code} left in English: ${english}`).not.toBe(
              english,
            );
        }
      }
    },
  );

  it("keeps every number and address of the English in each translation", () => {
    for (const page of Object.values(PAGES))
      for (const english of copy(page)) {
        const key = keyForEnglish(english) as string;
        const figures =
          english.match(/\d+(?!D)|hello@cuesoft\.io|\(⋯\)/g) ?? [];
        for (const [code, catalog] of Object.entries(CATALOGS))
          for (const figure of figures)
            expect(catalog[key], `${code}: ${english}`).toContain(figure);
      }
  });
});

const PICKED = [
  ["fr", fr],
  ["pt", pt],
  ["sw", sw],
  ["ar", ar],
] as const;

describe.each([
  ["Support", SupportPage, "Apparule Support"],
  ["Delete Account", DeleteAccountPage, "Delete Your Apparule Account"],
  ["Child Safety", ChildSafetyPage, "Apparule Child Safety Standards"],
  ["Privacy", PrivacyPage, "Apparule Privacy"],
])("the %s page", (_, Page, heading) => {
  it.each(PICKED)(
    "shows the page in the language picked: %s",
    async (code, catalog) => {
      window.localStorage.setItem(LOCALE_STORAGE_KEY, code);
      render(
        <I18nProvider>
          <Page />
        </I18nProvider>,
      );
      const title = (catalog as Record<string, string>)[
        keyForEnglish(heading) as string
      ];
      await waitFor(() =>
        expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(
          title,
        ),
      );
      // No sentence of its own copy is left in English.
      const left = [...copy(PAGES[_ as keyof typeof PAGES])].filter(
        (english) =>
          english.length > 24 &&
          !SAME[code]?.includes(english) &&
          (document.body.textContent ?? "").includes(english),
      );
      expect(left).toEqual([]);
    },
  );
});

describe("the language strip on a public page", () => {
  it("lists the five languages, each in itself, and the pick changes the page and its direction", async () => {
    render(
      <I18nProvider>
        <SupportPage />
      </I18nProvider>,
    );
    const strip = screen.getByTestId("public-language");
    const buttons = strip.querySelectorAll("button");
    expect(buttons).toHaveLength(LOCALES.length);
    expect([...buttons].map((b) => b.textContent)).toEqual([
      "English",
      "Français",
      "Português",
      "Kiswahili",
      "العربية",
    ]);
    expect(screen.getByRole("button", { name: "English" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );

    await act(async () =>
      screen.getByRole("button", { name: "العربية" }).click(),
    );
    await waitFor(() =>
      expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(
        (ar as Record<string, string>)[
          keyForEnglish("Apparule Support") as string
        ],
      ),
    );
    expect(document.documentElement.dir).toBe("rtl");
    expect(window.localStorage.getItem(LOCALE_STORAGE_KEY)).toBe("ar");
    expect(screen.getByRole("button", { name: "العربية" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );

    await act(async () =>
      screen.getByRole("button", { name: "English" }).click(),
    );
    await waitFor(() =>
      expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(
        ENGLISH[keyForEnglish("Apparule Support") as string],
      ),
    );
    expect(document.documentElement.dir).toBe("ltr");
  });
});

describe("the landing page", () => {
  it("has every brand line in the catalog in each language, other than the words that read the same", () => {
    const same = ["FAQ", "13+", "Legal", "Cuesoft Inc."];
    for (const part of [HERO, SECTION_COPY, STEPS, NAV_LINKS, FOOTER])
      for (const english of copy(part)) {
        if (same.includes(english) || english.length < 4) continue;
        const key = keyForEnglish(english) as string;
        expect(key, `no catalog entry for "${english}"`).toBeDefined();
        for (const [code, catalog] of Object.entries(CATALOGS))
          if (!SAME[code]?.includes(english))
            expect(catalog[key], `${code}: ${english}`).not.toBe(english);
      }
  });

  it.each(PICKED)(
    "shows its headline in the language picked: %s",
    async (code, catalog) => {
      window.localStorage.setItem(LOCALE_STORAGE_KEY, code);
      render(
        <I18nProvider>
          <LandingPage />
        </I18nProvider>,
      );
      const headline = (catalog as Record<string, string>)[
        keyForEnglish(HERO.headline) as string
      ];
      await waitFor(() =>
        expect(screen.getByRole("heading", { level: 1 })).toHaveTextContent(
          headline,
        ),
      );
    },
  );
});
