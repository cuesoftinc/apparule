// /llms.txt: every link on this deployment's own host resolves to a route and a section that exist, and the copy names no country.
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { join, resolve } from "node:path";
import { afterEach, describe, expect, it, vi } from "vitest";
import { GET } from "@/app/llms.txt/route";
import { llmsTxt } from "./llms";

afterEach(() => vi.unstubAllEnvs());

const APP = resolve("src/app");
const SECTIONS = resolve("src/components");

function ids(dir: string): Set<string> {
  const found = new Set<string>();
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      for (const id of ids(path)) found.add(id);
    } else if (/\.tsx$/.test(entry.name) && !/\.test\./.test(entry.name)) {
      for (const match of readFileSync(path, "utf8").matchAll(
        /\bid="([a-z-]+)"/g,
      ))
        found.add(match[1]);
    }
  }
  return found;
}

const SECTION_IDS = new Set([
  ...ids(join(SECTIONS, "landing")),
  ...ids(join(SECTIONS, "home")),
]);

const linksOf = (text: string) =>
  [...text.matchAll(/^- \[([^\]]+)\]\(([^)]+)\): (.+)$/gm)].map(
    ([, label, url, summary]) => ({ label, url, summary }),
  );

function routeExists(pathname: string): boolean {
  const dir = join(APP, ...pathname.split("/").filter(Boolean));
  return ["page.tsx", "route.ts"].some((file) => existsSync(join(dir, file)));
}

describe.each([
  ["open-source", "open-source", "https://apparule.cuesoft.io"],
  ["commercial", "", "https://apparule.com"],
])("llms.txt on the %s edition", (_name, edition, origin) => {
  const text = () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", edition);
    return llmsTxt();
  };

  it("links every page of its own host to a route and a section that exist", () => {
    const own = linksOf(text()).filter(({ url }) => url.startsWith(origin));
    expect(own.length).toBeGreaterThanOrEqual(9);
    for (const { url } of own) {
      const { pathname, hash } = new URL(url);
      expect(routeExists(pathname), url).toBe(true);
      if (hash) expect(SECTION_IDS.has(hash.slice(1)), url).toBe(true);
    }
  });

  it("names no other deployment's host", () => {
    const other = edition
      ? "https://apparule.com"
      : "https://apparule.cuesoft.io";
    expect(text()).not.toContain(other);
  });
});

describe("llms.txt, edition by edition", () => {
  it("adds the open-source pages, the repository and the community on the open-source edition only", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const open = llmsTxt();
    for (const anchor of ["developers", "self-host", "community", "faq"])
      expect(open).toContain(`https://apparule.cuesoft.io/#${anchor})`);
    expect(open).toContain("(https://github.com/cuesoftinc/apparule)");
    expect(open).toContain("MIT licensed");
    expect(open).toContain("An open-source product by CueLABS".slice(3));
    expect(open).toContain("cuelabs@cuesoft.io");

    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const commercial = llmsTxt();
    for (const anchor of ["developers", "self-host", "community", "faq"])
      expect(commercial).not.toContain(`#${anchor})`);
    expect(commercial).not.toContain("github.com/cuesoftinc/apparule");
    expect(commercial).toContain("a product of Cuesoft Inc.");
  });

  it("lists the App Store and Google Play listings on the commercial edition only", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const commercial = llmsTxt();
    expect(commercial).toContain("## Get the App");
    expect(commercial).toContain(
      "(https://apps.apple.com/app/apparule/id6844109334)",
    );
    expect(commercial).toContain(
      "(https://play.google.com/store/apps/details?id=io.cuesoft.apparule)",
    );
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(llmsTxt()).not.toContain("## Get the App");
  });

  it("follows NEXT_PUBLIC_SITE_URL", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    const body = llmsTxt();
    expect(body).toContain("(https://atelier.example/docs/api)");
    expect(body).toContain("Source: https://atelier.example");
    expect(body).not.toContain("https://apparule.cuesoft.io");
  });
});

describe("the /llms.txt route", () => {
  it("serves the text as plain text", async () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    const response = GET();
    expect(response.headers.get("content-type")).toBe(
      "text/plain; charset=utf-8",
    );
    expect(await response.text()).toBe(llmsTxt());
  });
});
