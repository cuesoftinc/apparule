// @vitest-environment node
// Every mock route answers an empty 404 unless NEXT_PUBLIC_TEST_MODE is exactly "true".
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetReelsStore } from "@/mocks/reels-store";
import { resetStore } from "@/mocks/store";

const MOCK_DIR = __dirname;
const APP_DIR = join(__dirname, "..", "..");
const METHODS = ["GET", "POST", "PUT", "PATCH", "DELETE", "HEAD", "OPTIONS"];

const walk = (dir: string): string[] =>
  readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    return statSync(path).isDirectory() ? walk(path) : [path];
  });

const routeFiles = walk(MOCK_DIR).filter((f) => /\/route\.tsx?$/.test(f));

const modules = import.meta.glob<Record<string, unknown>>("./**/route.ts");

type Handler = (request: Request, ctx: unknown) => Promise<Response>;

const anyParams = {
  params: Promise.resolve(new Proxy({}, { get: () => "x" })),
};

const handlers = async () => {
  const out: { id: string; method: string; call: () => Promise<Response> }[] =
    [];
  for (const file of routeFiles) {
    const rel = "./" + relative(MOCK_DIR, file).replaceAll("\\", "/");
    const load = modules[rel];
    expect(load, `${rel} not loaded by the glob`).toBeDefined();
    const mod = await load();
    for (const method of METHODS) {
      const fn = mod[method] as Handler | undefined;
      if (!fn) continue;
      out.push({
        id: `${method} ${rel}`,
        method,
        call: () =>
          fn(
            new Request("http://test/api/mock/v1/x", {
              method,
              ...(method === "GET" || method === "HEAD" ? {} : { body: "{}" }),
            }),
            anyParams,
          ),
      });
    }
  }
  return out;
};

beforeEach(() => {
  resetStore();
  resetReelsStore();
});

afterEach(() => {
  vi.unstubAllEnvs();
  resetStore();
  resetReelsStore();
});

describe("mock API closed outside TEST_MODE", () => {
  it("reads every mock route handler from the filesystem", async () => {
    expect(routeFiles.length).toBeGreaterThan(100);
    expect((await handlers()).length).toBeGreaterThanOrEqual(routeFiles.length);
  });

  it.each([undefined, "", "false", "TRUE", "1", "true "])(
    "answers an empty 404 on every route and method with NEXT_PUBLIC_TEST_MODE=%j",
    async (value) => {
      if (value === undefined) vi.stubEnv("NEXT_PUBLIC_TEST_MODE", undefined);
      else vi.stubEnv("NEXT_PUBLIC_TEST_MODE", value);
      const all = await handlers();
      const open: string[] = [];
      for (const h of all) {
        const res = await h.call();
        const text = await res.text();
        if (res.status !== 404 || text !== "")
          open.push(`${h.id} -> ${res.status}`);
      }
      expect(all.length).toBeGreaterThan(100);
      expect(open).toEqual([]);
    },
  );

  it("opens every route with NEXT_PUBLIC_TEST_MODE=true", async () => {
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
    const all = await handlers();
    const closed: string[] = [];
    for (const h of all) {
      const res = await h.call();
      const text = await res.text();
      if (res.status === 404 && text === "") closed.push(h.id);
    }
    expect(closed).toEqual([]);
  });

  it("serves fixture data with TEST_MODE and nothing without", async () => {
    const { GET } = await import("./v1/me/route");
    const request = () => new Request("http://test/api/mock/v1/me");
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
    const open = await GET(request());
    expect(open.status).toBe(200);
    expect((await open.json()).id).toBeTruthy();
    vi.stubEnv("NEXT_PUBLIC_TEST_MODE", undefined);
    const shut = await GET(request());
    expect(shut.status).toBe(404);
    expect(await shut.text()).toBe("");
  });
});

describe("no other mock or dev-only route is reachable in a non-test build", () => {
  it("allows only the audited route handlers outside api/mock", () => {
    const outside = walk(APP_DIR)
      .filter((f) => /\/route\.tsx?$/.test(f) && !f.startsWith(MOCK_DIR))
      .map((f) => relative(APP_DIR, f))
      .sort();
    // The two .well-known files are static universal-link manifests (R32).
    expect(outside).toEqual([
      ".well-known/apple-app-site-association/route.ts",
      ".well-known/assetlinks.json/route.ts",
      "api/github-stars/route.ts",
      "api/v1/[...path]/route.ts",
      "docs/api/openapi.yaml/route.ts",
      "llms.txt/route.ts",
      "og/[kind]/[id]/route.tsx",
    ]);
  });

  it("gives every /dev page a production guard or a dev-only extension", () => {
    const pages = walk(join(APP_DIR, "dev")).filter((f) =>
      /\/page(\.dev)?\.tsx?$/.test(f),
    );
    expect(pages.length).toBeGreaterThan(0);
    for (const page of pages) {
      if (/\.dev\.tsx?$/.test(page)) continue;
      const src = readFileSync(page, "utf8");
      expect(src, relative(APP_DIR, page)).toMatch(
        /NODE_ENV === "production" && !env\.testMode[\s\S]*notFound\(\)/,
      );
    }
  });

  it("keeps mock handlers free of their own env reads", () => {
    for (const file of routeFiles) {
      expect(readFileSync(file, "utf8"), relative(MOCK_DIR, file)).not.toMatch(
        /process\.env/,
      );
    }
  });
});
