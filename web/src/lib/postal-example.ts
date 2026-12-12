const EXAMPLES: Record<string, string> = {
  US: "94107",
  GB: "SW1A 1AA",
  CA: "M5V 2T6",
  NG: "100001",
  GH: "GA-123-4567",
  KE: "00100",
  ZA: "2196",
  DE: "10115",
  FR: "75001",
  NL: "1012 AB",
  AU: "2000",
  IN: "400001",
};

/** A postal code example in the picked country's shape; none for a country without one. */
export function postalExample(country: string | undefined): string | undefined {
  return country ? EXAMPLES[country.toUpperCase()] : undefined;
}
