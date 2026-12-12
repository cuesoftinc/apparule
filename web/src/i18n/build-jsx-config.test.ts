import { readFileSync } from "node:fs";
import { describe, expect, it } from "vitest";

const read = (file: string) =>
  JSON.parse(readFileSync(file, "utf8")) as {
    compilerOptions?: { jsx?: string; jsxImportSource?: string };
  };

// next.config.ts builds with tsconfig.build.json, and Turbopack's production build does not take
// jsx options through `extends`: without them here, marked text (N_) stays English on deployed pages.
describe("the production build compiles JSX with the i18n runtime", () => {
  it("tsconfig.build.json names the same jsx runtime as tsconfig.json", () => {
    const dev = read("tsconfig.json").compilerOptions;
    const build = read("tsconfig.build.json").compilerOptions;
    expect(dev?.jsxImportSource).toBe("@/i18n");
    expect(build?.jsx).toBe(dev?.jsx);
    expect(build?.jsxImportSource).toBe(dev?.jsxImportSource);
  });
});
