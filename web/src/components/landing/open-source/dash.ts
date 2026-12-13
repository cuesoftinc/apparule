import { tNow } from "@/i18n/marker";

/** The copy as written, with a no-break space before each em dash so no line of the chapter opens with one. */
export function keepDash(text: string): string {
  return tNow(text).replace(/ —/g, " —");
}
