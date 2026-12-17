/**
 * A complete `MediaQueryList` for tests. jsdom 31.3 ships its own `matchMedia` whose lists keep `addEventListener` on the prototype, so a mock
 * that spreads one (`{ ...original(query) }`) or lists only `matches` loses the listener methods the code under test calls. Build every mock
 * from this, never from a hand-written object, so a new jsdom cannot break it again.
 */
export function mediaQueryList(
  query: string,
  matches = false,
  overrides: Partial<MediaQueryList> = {},
): MediaQueryList {
  const base = {
    matches,
    media: query,
    onchange: null,
    addListener: () => {},
    removeListener: () => {},
    addEventListener: () => {},
    removeEventListener: () => {},
    dispatchEvent: () => false,
  } as MediaQueryList;
  // Descriptors, not a spread, so a getter override (a live `matches`) stays live.
  return Object.defineProperties(
    base,
    Object.getOwnPropertyDescriptors(overrides),
  );
}

/** `window.matchMedia` stand-in: `matcher` decides `matches` per query (a boolean answers every query). */
export function matchMediaStub(
  matcher: boolean | ((query: string) => boolean) = false,
): typeof window.matchMedia {
  return (query: string) =>
    mediaQueryList(
      query,
      typeof matcher === "function" ? matcher(query) : matcher,
    );
}

/** `window.matchMedia` from a factory that builds each list with mediaQueryList (a suite that drives change listeners itself). */
export function matchMediaWith(
  make: (query: string) => MediaQueryList,
): typeof window.matchMedia {
  return make;
}
