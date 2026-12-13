"use client";

// The interface language: the visitor's pick (kept in a cookie so the server
// writes the right <html lang dir>), else the browser's. `useT` is the one
// way a screen asks for a string; without a provider it answers in English.
import {
  createContext,
  Fragment,
  useCallback,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useSyncExternalStore,
  useState,
  type ReactNode,
} from "react";
import { setActiveLocale } from "./active";
import { setRenderTranslator } from "./marker";
import {
  DEFAULT_LOCALE,
  LANG_PARAM,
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
    // Only a key the catalog owns, or an English sentence it holds, is
    // translated; any other text (a name, a server value) comes back as it is.
    const key = Object.hasOwn(ENGLISH, keyOrEnglish)
      ? keyOrEnglish
      : keyForEnglish(keyOrEnglish);
    if (key === undefined || !Object.hasOwn(ENGLISH, key)) return keyOrEnglish;
    const own = Object.hasOwn(messages, key) ? messages[key] : undefined;
    const text = typeof own === "string" ? own : ENGLISH[key];
    return typeof text === "string" ? render(text, locale, args) : keyOrEnglish;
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

function readStoredPick(): Locale | null {
  try {
    const stored = window.localStorage.getItem(LOCALE_STORAGE_KEY);
    return isLocale(stored) ? stored : null;
  } catch {
    return null;
  }
}

/** The language named by ?lang= in the address, the address of that language's page. */
function readUrlPick(): Locale | null {
  try {
    const named = new URLSearchParams(window.location.search).get(LANG_PARAM);
    return isLocale(named) ? named : null;
  } catch {
    return null;
  }
}

// The address wins: a link to ?lang=fr opens in French whatever this device picked before.
function readPick(): Locale | null {
  return readUrlPick() ?? readStoredPick();
}

const pickListeners = new Set<() => void>();
function subscribePick(listener: () => void): () => void {
  pickListeners.add(listener);
  return () => pickListeners.delete(listener);
}
const noSubscription = () => () => undefined;

function persistPick(locale: Locale | null): void {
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

// A pick made in the picker also rewrites ?lang= when the address carries one,
// so the address and the page never name two languages.
function followPickInUrl(locale: Locale | null): void {
  try {
    const url = new URL(window.location.href);
    if (!url.searchParams.has(LANG_PARAM)) return;
    if (locale) url.searchParams.set(LANG_PARAM, locale);
    else url.searchParams.delete(LANG_PARAM);
    window.history.replaceState(window.history.state, "", url);
  } catch {
    // An address that cannot be rewritten stays as it is.
  }
}

function writePick(locale: Locale | null): void {
  persistPick(locale);
  followPickInUrl(locale);
  pickListeners.forEach((listener) => listener());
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
  // A pick kept on this device wins over the server's guess; with none, the
  // browser's own language list decides.
  const picked = useSyncExternalStore(
    subscribePick,
    readPick,
    () => initialPicked,
  );
  const device = useSyncExternalStore(
    noSubscription,
    () => negotiate(navigator.languages),
    () => initial,
  );
  const locale = picked ?? device;
  const [messages, setMessages] = useState<Messages>(ENGLISH);
  // A screen that shows a marked constant (N_) without asking for `t` would
  // keep its old text when the language changes, so the tree starts afresh.
  const [epoch, setEpoch] = useState(0);
  const shown = useRef<Messages>(ENGLISH);

  useEffect(() => {
    let alive = true;
    setActiveLocale(locale);
    document.documentElement.lang = locale;
    document.documentElement.dir = dirOf(locale);
    const ready = () => document.documentElement.removeAttribute("data-i18n");
    void loadMessages(locale)
      .then((loaded) => {
        if (!alive) return;
        if (loaded !== shown.current) {
          shown.current = loaded;
          setMessages(loaded);
          setEpoch((n) => n + 1);
        }
        // the new words are in the tree on the next frame
        requestAnimationFrame(ready);
      })
      .catch(ready);
    return () => {
      alive = false;
    };
  }, [locale]);

  // A visitor who arrives by a ?lang= link keeps that language on the pages they open next.
  useEffect(() => {
    const named = readUrlPick();
    if (named && readStoredPick() !== named) persistPick(named);
  }, []);

  const setLocale = useCallback((next: Locale | null) => {
    writePick(next);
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
  setRenderTranslator(value.t);
  return (
    <Context.Provider value={value}>
      <Fragment key={epoch}>{children}</Fragment>
    </Context.Provider>
  );
}
