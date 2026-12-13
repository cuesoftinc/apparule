// A lazy chunk from an earlier build reloads the page once onto the current
// one, and every lazy import in src goes through freshImport. Fails on a bare
// import() (a page opened before a deploy would show its fallback for good)
// or on a reload loop.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { freshImport } from "./fresh-import";

const SRC = join(__dirname, "..");

function sources(dir: string): string[] {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.(ts|tsx)$/.test(name) && !/\.test\.tsx?$/.test(name)
      ? [path]
      : [];
  });
}

describe("freshImport", () => {
  const reload = vi.fn();
  afterEach(() => {
    vi.unstubAllGlobals();
    window.sessionStorage.clear();
    reload.mockReset();
  });

  it("reloads once when a chunk is gone, then hands the error to the fallback", async () => {
    vi.stubGlobal("location", { ...window.location, reload });
    const gone = () => Promise.reject(new Error("Failed to load chunk"));
    void freshImport(gone);
    await vi.waitFor(() => expect(reload).toHaveBeenCalledTimes(1));
    await expect(freshImport(gone)).rejects.toThrow("Failed to load chunk");
    expect(reload).toHaveBeenCalledTimes(1);
  });

  it("passes a loaded module straight through", async () => {
    await expect(
      freshImport(() => Promise.resolve({ ok: 1 })),
    ).resolves.toEqual({ ok: 1 });
  });

  it("is the only way src imports code lazily", () => {
    const bare = sources(SRC).filter((path) =>
      readFileSync(path, "utf8")
        .split("\n")
        .some(
          (line) =>
            /(^|[^.\w])import\(/.test(line) &&
            !/freshImport\(\(\) => import\(/.test(line) &&
            !/typeof import\(/.test(line) &&
            !/^\s*(\/\/|\*)/.test(line),
        ),
    );
    expect(bare).toEqual([]);
  });
});
