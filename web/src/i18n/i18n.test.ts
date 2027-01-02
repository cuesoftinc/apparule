// The language catalogs and the rules around them.
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import {
  LOCALES,
  LOCALE_STORAGE_KEY,
  dirOf,
  isLocale,
  localeInitScript,
  negotiate,
} from "./config";
import { ENGLISH, keyForEnglish, render } from "./messages";
import ar from "./messages/ar.json";
import en from "./messages/en.json";
import fr from "./messages/fr.json";
import pt from "./messages/pt.json";
import sw from "./messages/sw.json";

const CATALOGS: Record<string, Record<string, string>> = { en, fr, pt, sw, ar };
const PLURAL = new Set(["zero", "one", "two", "few", "many", "other"]);

const BRANCH = /(=\d+|\b(zero|one|two|few|many|other))\s*$/;

const argsOf = (message: string) => {
  const names = new Set<string>();
  for (const m of message.matchAll(/\{(\w+)\s*(,|\})/g)) {
    // `=0{Today}` is a one-word branch body, not an argument.
    if (BRANCH.test(message.slice(0, m.index))) continue;
    if (!PLURAL.has(m[1]) && !m[1].startsWith("=")) names.add(m[1]);
  }
  return [...names].sort();
};

describe("catalogs", () => {
  it("reads the five languages", () => {
    expect(LOCALES).toEqual(["en", "fr", "pt", "sw", "ar"]);
    expect(Object.keys(en).length).toBeGreaterThan(1900);
  });

  for (const code of ["fr", "pt", "sw", "ar"]) {
    it(`${code} holds every English key and nothing else`, () => {
      const have = Object.keys(CATALOGS[code]);
      const want = Object.keys(en);
      expect(want.filter((k) => !(k in CATALOGS[code]))).toEqual([]);
      expect(have.filter((k) => !(k in en))).toEqual([]);
    });

    it(`${code} has no empty string and keeps every placeholder`, () => {
      const bad: string[] = [];
      for (const [key, text] of Object.entries(en)) {
        const other = CATALOGS[code][key];
        if (!other?.trim() || argsOf(other).join() !== argsOf(text).join()) {
          bad.push(key);
        }
      }
      expect(bad).toEqual([]);
    });
  }

  it("is the app's ARB files plus the web-only strings, and nothing else", () => {
    const dir = resolve(process.cwd(), "../mobile/flutter/lib/l10n");
    if (!existsSync(dir)) return;
    const webOnly: Record<string, Record<string, string>> = JSON.parse(
      readFileSync(resolve(process.cwd(), "src/i18n/web-only.json"), "utf8"),
    );
    for (const code of LOCALES) {
      const arb: Record<string, string> = JSON.parse(
        readFileSync(resolve(dir, `app_${code}.arb`), "utf8"),
      );
      const sources = {
        ...Object.fromEntries(
          Object.entries(arb).filter(([key]) => !key.startsWith("@")),
        ),
        ...Object.fromEntries(
          Object.entries(webOnly).map(([key, by]) => [key, by[code]]),
        ),
      };
      // A text that stands only in the built file is lost with the next sync-i18n.
      expect(CATALOGS[code]).toEqual(sources);
    }
  });
});

describe("language choice", () => {
  it("picks the best supported language of an Accept-Language header", () => {
    expect(negotiate("fr-CA,fr;q=0.9,en;q=0.8")).toBe("fr");
    expect(negotiate("de,pt-BR;q=0.7,en;q=0.5")).toBe("pt");
    expect(negotiate("sw-KE")).toBe("sw");
    expect(negotiate("ar-EG,ar;q=0.9")).toBe("ar");
    expect(negotiate("de,ja")).toBe("en");
    expect(negotiate(undefined)).toBe("en");
    expect(negotiate(["es", "ar"])).toBe("ar");
  });

  it("writes Arabic right to left and the rest left to right", () => {
    expect(dirOf("ar")).toBe("rtl");
    for (const code of ["en", "fr", "pt", "sw"] as const) {
      expect(dirOf(code)).toBe("ltr");
    }
    expect(isLocale("xx")).toBe(false);
  });
});

describe("messages", () => {
  it("finds a key by its English text", () => {
    expect(keyForEnglish("Explore")).toBeDefined();
    expect(keyForEnglish("no such sentence anywhere")).toBeUndefined();
  });

  it("fills arguments and chooses the plural form of the language", () => {
    expect(render("Hello {name}", "en", { name: "Ada" })).toBe("Hello Ada");
    const days = ENGLISH.vaultEyebrowDays;
    expect(render(days, "en", { days: 1 })).toBe("Measured 1 Day Ago");
    expect(render(days, "en", { days: 3 })).toBe("Measured 3 Days Ago");
    expect(render(ar.vaultEyebrowDays, "ar", { days: 2 })).toBe(
      "قيست قبل يومين",
    );
    expect(render(ar.vaultEyebrowDays, "ar", { days: 4 })).toContain("4");
    expect(render(fr.homeAgoHours, "fr", { count: 5 })).toBe("il y a 5 heures");
    expect(render(pt.homeAgoHours, "pt", { count: 1 })).toBe("há 1 hora");
    expect(render(sw.homeAgoHours, "sw", { count: 1 })).toBe("saa 1 iliyopita");
  });

  it("reads zero as singular in French and Portuguese, as their grammar does", () => {
    expect(render(fr.homeAgoMinutes, "fr", { count: 0 })).toBe(
      "il y a 0 minute",
    );
    expect(render(fr.homeAgoMinutes, "fr", { count: 1 })).toBe(
      "il y a 1 minute",
    );
    expect(render(fr.homeAgoMinutes, "fr", { count: 2 })).toBe(
      "il y a 2 minutes",
    );
    expect(render(pt.homeAgoHours, "pt", { count: 0 })).toBe("há 0 hora");
    expect(render(pt.homeAgoHours, "pt", { count: 2 })).toBe("há 2 horas");
    expect(render(fr.reviewsCount, "fr", { count: 0 })).toBe("Aucun avis");
    expect(render(pt.clientMeasuredAgo, "pt", { days: 0 })).toBe("Medido hoje");
    expect(render(fr.fashionWeeksCounts, "fr", { runways: 1, events: 0 })).toBe(
      "1 défilé · 0 événement",
    );
  });

  it("names one of something in the singular in Swahili", () => {
    expect(render(sw.vaultSessionCount, "sw", { count: 1 })).toBe(
      "kipimo kimoja",
    );
    expect(render(sw.vaultSessionCount, "sw", { count: 4 })).toBe("vipimo 4");
    expect(render(sw.wholesaleMinOrder, "sw", { units: 1 })).toBe(
      "Oda ya chini: kipande kimoja",
    );
    expect(render(sw.tryOnReadyIn, "sw", { days: 1 })).toBe(
      "Tayari ndani ya siku moja",
    );
    expect(render(sw.tryOnReadyIn, "sw", { days: 3 })).toBe(
      "Tayari ndani ya siku 3",
    );
  });

  it("keeps a one form in every French and Portuguese count, and a plural in every Swahili one", () => {
    const counts = Object.keys(en).filter((key) =>
      CATALOGS.en[key].includes(", plural,"),
    );
    expect(counts.length).toBeGreaterThan(20);
    for (const code of ["fr", "pt"]) {
      for (const key of counts) {
        expect(CATALOGS[code][key], `${code}.${key}`).not.toContain("=1{");
      }
    }
    for (const key of counts) {
      expect(sw[key as keyof typeof sw], `sw.${key}`).toContain(", plural,");
    }
  });
});

describe("the first-paint script", () => {
  it("reads the stored language by a key that needs no escaping, and lists every locale", () => {
    expect(LOCALE_STORAGE_KEY).toMatch(/^[\w.-]+$/);
    expect(localeInitScript).toContain(`getItem("${LOCALE_STORAGE_KEY}")`);
    for (const locale of LOCALES)
      expect(localeInitScript).toContain(`"${locale}"`);
    expect(() => new Function(localeInitScript)).not.toThrow();
    expect(localeInitScript).toContain('setAttribute("data-i18n","loading")');
  });
});
