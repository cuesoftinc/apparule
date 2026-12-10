// @vitest-environment node
// A dialog's scrim covers the whole app, the rail included (7 Dec 2026: the
// Vault, New Event and Post dialogs dimmed the page but left the rail bright
// beside them). The rail's column is sticky at z-40, so a scrim under z-40
// paints below it; every Radix overlay in src sits at z-40 or above, where
// it also comes later in the page than the rail and wins the tie.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");
const RAIL_LAYER = 40;
const OVERLAY = /<RadixDialog\.Overlay\b[^<]*?(?:\/>|>)/g;
const Z = /\bz-(?:\[(\d+)\]|(\d+)\b)/g;

function sources(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      if (entry.name !== "generated") out.push(...sources(path));
    } else if (/\.tsx$/.test(entry.name) && !/\.test\./.test(entry.name)) {
      out.push(path);
    }
  }
  return out;
}

/** Every overlay's z values, as `file:line: z`. */
function overlays(file: string, text: string) {
  const found: { at: string; z: number[] }[] = [];
  for (const m of text.matchAll(OVERLAY)) {
    const line = text.slice(0, m.index).split("\n").length;
    const z = [...m[0].matchAll(Z)].map((v) => Number(v[1] ?? v[2]));
    found.push({ at: `${file}:${line}`, z });
  }
  return found;
}

const faults = (found: { at: string; z: number[] }[]) =>
  found
    .filter(({ z }) => z.length === 0 || z.some((v) => v < RAIL_LAYER))
    .map(({ at, z }) => `${at}: z ${z.length ? z.join(", ") : "none"}`);

describe("dialog scrims cover the rail", () => {
  const found = sources(SRC).flatMap((file) =>
    overlays(relative(SRC, file), readFileSync(file, "utf8")),
  );

  it("reads every overlay", () => {
    expect(found.length).toBeGreaterThanOrEqual(9);
  });

  it("no overlay sits below the rail's layer", () => {
    expect(faults(found)).toEqual([]);
  });

  it("the scan catches a scrim under the rail", () => {
    const probe = [
      '<RadixDialog.Overlay className="fixed inset-0 z-30 bg-scrim/40" />',
      '<RadixDialog.Overlay\n  className={clsx(\n    "fixed inset-0",\n    raised ? "z-[45]" : "z-30",\n  )}\n/>',
      '<RadixDialog.Overlay className="fixed inset-0 bg-black/50" />',
      '<RadixDialog.Overlay className="fixed inset-0 z-40 bg-black/50" />',
    ].join("\n");
    expect(faults(overlays("probe", probe))).toEqual([
      "probe:1: z 30",
      "probe:2: z 45, 30",
      "probe:8: z none",
    ]);
  });
});
