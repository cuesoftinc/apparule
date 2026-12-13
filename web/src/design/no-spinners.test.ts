// @vitest-environment node
// Loading is skeleton, never a spinner: every loading state mirrors the loaded
// layout, and a splash is the logo on its ground. A spinner survives only
// inside a button's own pending state (a Save or Sign In being pressed) and in
// the component gallery that shows the part. This scan reads every source file
// and fails on a Spinner import or an animate-spin class anywhere else.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");

/** The Spinner part, the buttons that carry a pending state, and the gallery. */
const ALLOWED = new Set([
  "components/ui/Spinner.tsx",
  "components/ui/Button.tsx",
  "components/ui/AppleAuthButton.tsx",
  "components/ui/GoogleAuthButton.tsx",
  "app/dev/components/gallery.tsx",
]);

const SPINNER = /\bSpinner\b|\banimate-spin\b|\bborder-t-transparent\b/;

function sources(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return sources(path);
    return /\.(tsx?|css)$/.test(entry.name) && !/\.test\.tsx?$/.test(entry.name)
      ? [path]
      : [];
  });
}

describe("no in-content spinners", () => {
  const files = sources(SRC).map((path) => ({
    rel: relative(SRC, path).split("\\").join("/"),
    text: readFileSync(path, "utf8"),
  }));

  it("reads the sources", () => {
    // A scan that read nothing would pass anything.
    console.log(`no-spinners: scanned ${files.length} files`);
    expect(files.length).toBeGreaterThan(100);
    expect(files.some((f) => ALLOWED.has(f.rel))).toBe(true);
  });

  it("uses a spinner only in a button's pending state and the gallery", () => {
    const offenders = files
      .filter((f) => !ALLOWED.has(f.rel) && SPINNER.test(f.text))
      .map((f) => f.rel);
    expect(offenders).toEqual([]);
  });
});
