import "@testing-library/jest-dom/vitest";
import { vi } from "vitest";
import { matchMediaStub } from "@/test-support/match-media";

// next/font/google only resolves inside the Next build; its loaders return a class name and a variable.
vi.mock("next/font/google", () => {
  const loader = (name: string) => () => ({
    className: `font-${name}`,
    variable: `--font-${name}`,
    style: { fontFamily: name },
  });
  return {
    Space_Grotesk: loader("space-grotesk"),
    Plus_Jakarta_Sans: loader("plus-jakarta-sans"),
    JetBrains_Mono: loader("jetbrains-mono"),
    IBM_Plex_Sans_Arabic: loader("ibm-plex-sans-arabic"),
  };
});

// next/font/local is the same: the Next build owns it.
vi.mock("next/font/local", () => ({
  default: () => ({
    className: "font-local",
    variable: "--font-local",
    style: { fontFamily: "local" },
  }),
}));

// Node ≥22 defines an experimental global `localStorage` (undefined unless
// --localstorage-file is passed) that shadows jsdom's implementation under
// vitest. Install a plain in-memory Web Storage for tests.
class MemoryStorage implements Storage {
  private map = new Map<string, string>();

  get length(): number {
    return this.map.size;
  }
  clear(): void {
    this.map.clear();
  }
  getItem(key: string): string | null {
    return this.map.has(key) ? (this.map.get(key) as string) : null;
  }
  key(index: number): string | null {
    return [...this.map.keys()][index] ?? null;
  }
  removeItem(key: string): void {
    this.map.delete(key);
  }
  setItem(key: string, value: string): void {
    this.map.set(key, String(value));
  }
}

// jsdom lacks a handful of APIs the Radix primitives touch.
if (typeof window !== "undefined") {
  window.HTMLElement.prototype.scrollIntoView ??= () => {};
  window.HTMLElement.prototype.hasPointerCapture ??= () => false;
  window.HTMLElement.prototype.setPointerCapture ??= () => {};
  window.HTMLElement.prototype.releasePointerCapture ??= () => {};
  window.ResizeObserver ??= class {
    observe() {}
    unobserve() {}
    disconnect() {}
  } as unknown as typeof ResizeObserver;
  // jsdom 31.3 has its own matchMedia, which answers true for (hover: hover): every suite starts from "nothing matches" instead.
  window.matchMedia = matchMediaStub();
}

// Vitest wraps URL.createObjectURL to copy a jsdom Blob's bytes into a Node Blob, and from jsdom 31.3 it cannot read them ("Vitest cannot
// read the bytes of a jsdom Blob"). No suite reads an object URL's bytes, so every one gets an opaque blob: URL and no bytes are read.
// Plain functions, so vi.restoreAllMocks() leaves them be; a suite that needs a fixed URL still assigns its own.
{
  let objectUrls = 0;
  URL.createObjectURL = () => `blob:http://localhost:3000/test-${++objectUrls}`;
  URL.revokeObjectURL = () => {};
}

for (const name of ["localStorage", "sessionStorage"] as const) {
  const existing = (globalThis as Record<string, unknown>)[name];
  if (!existing || typeof (existing as Storage).getItem !== "function") {
    Object.defineProperty(globalThis, name, {
      value: new MemoryStorage(),
      writable: true,
      configurable: true,
    });
  }
}

// A server component asks `getT()` for the request's language; a test has no
// request, so it reads English. `translatorFor` reads the named language's catalog.
vi.mock("@/i18n/server", async () => {
  const { ENGLISH, keyForEnglish, loadMessages, render } =
    await import("@/i18n/messages");
  const translatorFor = async (locale: "en" | "fr" | "pt" | "sw" | "ar") => {
    const messages = await loadMessages(locale);
    return (text: string, args?: Record<string, string | number>) => {
      const key = Object.hasOwn(ENGLISH, text) ? text : keyForEnglish(text);
      if (key === undefined) return text;
      return render(messages[key] ?? ENGLISH[key], locale, args);
    };
  };
  return {
    requestLocale: async () => "en",
    getT: async () => translatorFor("en"),
    translatorFor,
  };
});

// Every suite but the landing-part one renders with the whole English catalog, as every route but the home page does.
import { loadFullEnglish } from "@/i18n/messages";
await loadFullEnglish();
