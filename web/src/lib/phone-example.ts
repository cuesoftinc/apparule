import { DIAL_CODES } from "@/auth/identifier";

/** A phone example in the picked country's calling code; a neutral one until a country is picked. */
export function phoneExample(country: string | undefined): string {
  const dial = country ? DIAL_CODES[country.toUpperCase()] : undefined;
  return dial ? `+${dial} 555 012 3456` : "+00 555 012 3456";
}
