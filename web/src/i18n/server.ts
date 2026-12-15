import { cookies, headers } from "next/headers";
import {
  DEFAULT_LOCALE,
  LOCALE_COOKIE,
  isLocale,
  negotiate,
  type Locale,
} from "./config";
import {
  ENGLISH,
  keyForEnglish,
  loadFullEnglish,
  loadMessages,
  render,
} from "./messages";

type Args = Record<string, string | number>;

/** The language a request asks for: its cookie, else its Accept-Language. */
export async function requestLocale(): Promise<Locale> {
  const picked = (await cookies()).get(LOCALE_COOKIE)?.value;
  if (isLocale(picked)) return picked;
  return negotiate((await headers()).get("accept-language")) ?? DEFAULT_LOCALE;
}

/** `t()` for a server component: the same lookup as `useT()`, from the request. */
export async function getT(): Promise<(text: string, args?: Args) => string> {
  return translatorFor(await requestLocale());
}

/** `t()` for one named language, as a page's metadata needs for the language its address names. */
export async function translatorFor(
  locale: Locale,
): Promise<(text: string, args?: Args) => string> {
  await loadFullEnglish();
  const messages = await loadMessages(locale);
  return (text, args) => {
    const key = Object.hasOwn(ENGLISH, text) ? text : keyForEnglish(text);
    if (key === undefined || !Object.hasOwn(ENGLISH, key)) return text;
    const own = Object.hasOwn(messages, key) ? messages[key] : undefined;
    return render(typeof own === "string" ? own : ENGLISH[key], locale, args);
  };
}
