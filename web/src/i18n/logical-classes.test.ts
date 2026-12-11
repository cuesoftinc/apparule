// Right-to-left reading needs start and end in class names, never left and
// right. Anything that must stay physical is listed here with its reason.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative, resolve } from "node:path";
import { describe, expect, it } from "vitest";

const ROOT = resolve(process.cwd(), "src");
const PHYSICAL =
  /(?<![\w-])-?(?:pl|pr|ml|mr|left|right|scroll-pl|scroll-pr|border-l|border-r|rounded-l|rounded-r|rounded-tl|rounded-tr|rounded-bl|rounded-br)-(?:\d|\[|px\b|auto|full|1\/|0\b)|text-(?:left|right)\b/g;

/** File, then the physical class it may keep. */
const ALLOWED: [string, string][] = [];

/**
 * A translate that moves along the x axis: centring on a `start-` offset needs
 * its twin under `rtl:` (the sign flips), and every other one must say why it
 * stays as it is.
 */
const TRANSLATE_X =
  /(?<![\w[\]:-])((?:[\w[\]()=%+.,*/-]+:)*)(-?)translate-x-([^\s"'`]+)/g;

/** Whether `cls` is one whole class of the line, not the tail of a longer one. */
const hasClass = (code: string, cls: string) =>
  code.split(/[\s"'`]+/).includes(cls);

/** File, the class and why it does not flip. */
const FIXED_TRANSLATE: [string, string, string][] = [
  [
    "components/landing/RunwayVideo.tsx",
    "-translate-x-1/2",
    "the thumb of a media scrubber that advances left to right in every language, placed by a physical left",
  ],
  [
    "components/ui/Skeleton.tsx",
    "after:-translate-x-full",
    "a loading shimmer is not content and sweeps the same way in every language",
  ],
];

function files(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return files(path);
    return /\.(tsx|ts)$/.test(name) && !/\.test\./.test(name) ? [path] : [];
  });
}

describe("logical class names", () => {
  it("uses start and end, not left and right", () => {
    const found: string[] = [];
    let scanned = 0;
    for (const file of files(ROOT)) {
      if (file.includes(`${"/"}i18n${"/"}`)) continue;
      scanned += 1;
      for (const line of readFileSync(file, "utf8").split("\n")) {
        const code = line.trim();
        if (
          code.startsWith("//") ||
          code.startsWith("*") ||
          code.startsWith("/*")
        )
          continue;
        for (const m of code.matchAll(PHYSICAL)) {
          const rel = relative(ROOT, file);
          if (!ALLOWED.some(([f, c]) => f === rel && c === m[0])) {
            found.push(`${rel}: ${m[0]}`);
          }
        }
      }
    }
    expect(scanned).toBeGreaterThan(300);
    expect(found).toEqual([]);
  });

  it("flips every translate-x under rtl: or says why it stays", () => {
    const found: string[] = [];
    let seen = 0;
    for (const file of files(ROOT)) {
      if (file.includes(`${"/"}i18n${"/"}`)) continue;
      const rel = relative(ROOT, file);
      for (const line of readFileSync(file, "utf8").split("\n")) {
        const code = line.trim();
        if (
          code.startsWith("//") ||
          code.startsWith("*") ||
          code.startsWith("/*")
        )
          continue;
        for (const m of code.matchAll(TRANSLATE_X)) {
          seen += 1;
          const [token, variants, sign, amount] = m;
          if (variants.split(":").includes("rtl")) continue;
          const twin = `${sign ? "" : "-"}translate-x-${amount}`;
          const flipped = [`${variants}rtl:${twin}`, `rtl:${variants}${twin}`];
          const flips = flipped.some((f) => hasClass(code, f));
          const fixed = FIXED_TRANSLATE.some(
            ([f, c]) => f === rel && c === token,
          );
          if (!flips && !fixed) found.push(`${rel}: ${token}`);
        }
      }
    }
    expect(seen).toBeGreaterThan(20);
    expect(found).toEqual([]);
  });

  it("finds a translate-x with no rtl twin and accepts one with it", () => {
    const flips = (code: string) =>
      [...code.matchAll(TRANSLATE_X)].map(([, variants, sign, amount]) => {
        const twin = `${sign ? "" : "-"}translate-x-${amount}`;
        return (
          variants.split(":").includes("rtl") ||
          hasClass(code, `${variants}rtl:${twin}`) ||
          hasClass(code, `rtl:${variants}${twin}`)
        );
      });
    expect(flips("start-1/2 -translate-x-1/2")).toEqual([false]);
    expect(flips("start-1/2 -translate-x-1/2 rtl:translate-x-1/2")).toEqual([
      true,
      true,
    ]);
    expect(
      flips("md:start-1/2 md:-translate-x-1/2 md:rtl:translate-x-1/2"),
    ).toEqual([true, true]);
    expect(flips("-translate-x-1/2 md:rtl:translate-x-1/2")).toEqual([
      false,
      true,
    ]);
    expect(
      flips(
        "translate-x-0.5 rtl:-translate-x-0.5 data-[state=checked]:translate-x-[22px] rtl:data-[state=checked]:-translate-x-[22px]",
      ),
    ).toEqual([true, true, true, true]);
  });
});
