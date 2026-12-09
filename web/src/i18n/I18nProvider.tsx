"use client";

// The interface language: the visitor's pick (kept in a cookie so the server
// writes the right <html lang dir>), else the browser's. `useT` is the one
// way a screen asks for a string; without a provider it answers in English.
import {
  createContext,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useState,
  type ReactNode,
} from "react";
import { setActiveLocale } from "./active";
import {
  DEFAULT_LOCALE,
  LOCALE_COOKIE,
  LOCALE_STORAGE_KEY,
  dirOf,
  isLocale,
  negotiate,
  type Locale,
} from "./config";
import {
  ENGLISH,
  keyForEnglish,
  loadMessages,
  render,
  type Messages,
} from "./messages";

type Args = Record<string, string | number>;

export interface I18n {
  locale: Locale;
  dir: "ltr" | "rtl";
  /** The language the visitor picked; null follows the browser. */
  picked: Locale | null;
  /** A string by its catalog key, or by its English text. */
  t: (keyOrEnglish: string, args?: Args) => string;
  setLocale: (locale: Locale | null) => void;
}

function makeT(locale: Locale, messages: Messages) {
  return (keyOrEnglish: string, args?: Args): string => {
    const key =
      keyOrEnglish in ENGLISH ? keyOrEnglish : keyForEnglish(keyOrEnglish);
    const text = key ? (messages[key] ?? ENGLISH[key]) : keyOrEnglish;
    return render(text, locale, args);
  };
}

const FALLBACK: I18n = {
  locale: DEFAULT_LOCALE,
  dir: "ltr",
  picked: null,
  t: makeT(DEFAULT_LOCALE, ENGLISH),
  setLocale: () => undefined,
};

const Context = createContext<I18n>(FALLBACK);

export function useI18n(): I18n {
  return useContext(Context);
}

export function useT(): I18n["t"] {
  return useContext(Context).t;
}

function readPick(): Locale | null {
  try {
    const stored = window.localStorage.getItem(LOCALE_STORAGE_KEY);
    return isLocale(stored) ? stored : null;
  } catch {
    return null;
  }
}

function writePick(locale: Locale | null): void {
  try {
    if (locale) window.localStorage.setItem(LOCALE_STORAGE_KEY, locale);
    else window.localStorage.removeItem(LOCALE_STORAGE_KEY);
  } catch {
    // A browser with storage off keeps the cookie alone.
  }
  document.cookie = locale
    ? `${LOCALE_COOKIE}=${locale}; path=/; max-age=31536000; samesite=lax`
    : `${LOCALE_COOKIE}=; path=/; max-age=0; samesite=lax`;
}

/** `initial` is what the server chose from the cookie or Accept-Language. */
export function I18nProvider({
  initial = DEFAULT_LOCALE,
  initialPicked = null,
  children,
}: {
  initial?: Locale;
  initialPicked?: Locale | null;
  children: ReactNode;
}) {
  const [picked, setPicked] = useState<Locale | null>(initialPicked);
  const [locale, setLocaleState] = useState<Locale>(initial);
  const [messages, setMessages] = useState<Messages>(ENGLISH);

  // A pick kept on this device wins over the server's guess; with none, the
  // browser's own language list decides.
  useEffect(() => {
    const stored = readPick();
    const next = stored ?? negotiate(navigator.languages);
    setPicked(stored);
    setLocaleState(next);
  }, []);

  useEffect(() => {
    let alive = true;
    setActiveLocale(locale);
    document.documentElement.lang = locale;
    document.documentElement.dir = dirOf(locale);
    void loadMessages(locale).then((loaded) => alive && setMessages(loaded));
    return () => {
      alive = false;
    };
  }, [locale]);

  const setLocale = useCallback((next: Locale | null) => {
    writePick(next);
    setPicked(next);
    setLocaleState(next ?? negotiate(navigator.languages));
  }, []);

  const value = useMemo<I18n>(
    () => ({
      locale,
      dir: dirOf(locale),
      picked,
      t: makeT(locale, messages),
      setLocale,
    }),
    [locale, messages, picked, setLocale],
  );
  return <Context.Provider value={value}>{children}</Context.Provider>;
}

/** Translates a plain string child by its English text; other nodes pass through. */
export function useTranslateNode(): (node: ReactNode) => ReactNode {
  const t = useT();
  return (node) => (typeof node === "string" ? t(node) : node);
}
