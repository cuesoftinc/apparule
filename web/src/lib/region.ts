// The browser's own region (ISO 3166 alpha-2), or null when its language
// names none: never a guessed default.
export function browserRegion(
  language: string | undefined = typeof navigator === "undefined"
    ? undefined
    : navigator.language,
): string | null {
  if (!language) return null;
  try {
    const region = new Intl.Locale(language).region;
    return region && /^[A-Z]{2}$/.test(region) ? region : null;
  } catch {
    return null;
  }
}
