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

const argsOf = (message: string) => {
  const names = new Set<string>();
  for (const m of message.matchAll(/\{(\w+)\s*(,|\})/g)) {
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

  it("is the app's ARB files, plus the web-only strings", () => {
    const dir = resolve(process.cwd(), "../mobile/flutter/lib/l10n");
    if (!existsSync(dir)) return;
    for (const code of LOCALES) {
      const arb = JSON.parse(
        readFileSync(resolve(dir, `app_${code}.arb`), "utf8"),
      );
      for (const [key, value] of Object.entries(arb)) {
        if (!key.startsWith("@")) expect(CATALOGS[code][key]).toBe(value);
      }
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
});

describe("the first-paint script", () => {
  it("reads the stored language by a key that needs no escaping, and lists every locale", () => {
    expect(LOCALE_STORAGE_KEY).toMatch(/^[\w.-]+$/);
    expect(localeInitScript).toContain(`getItem("${LOCALE_STORAGE_KEY}")`);
    for (const locale of LOCALES)
      expect(localeInitScript).toContain(`"${locale}"`);
    expect(() => new Function(localeInitScript)).not.toThrow();
  });
});
