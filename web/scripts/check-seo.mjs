#!/usr/bin/env node
/**
 * SEO route guard. Every page.tsx under src/app is listed once in src/lib/seo-routes.json as public (static or
 * dynamic), redirect or private. A route in none of them fails, so a new page cannot ship unclassified.
 *   public   its source sets generateMetadata or metadata through a helper that emits title, description, canonical
 *            and og:image (pageMetadata, localizedPageMetadata, postMetadata, profileMetadata, cardImage), and it
 *            carries no noindex (an orphan noindex on a public page removes it from search)
 *   private  noindex in the page or a layout above it (a redirect-only page carries nothing), and listed for
 *            robots.txt, which reads the same file
 * robots.ts and sitemap.ts must read the same table; the vitest suites and e2e/seo.spec.ts check what they emit.
 * `--self-test` plants an unclassified route, a public page with no metadata, a private page with no noindex and a
 * public page with a noindex, and requires the check to catch each.
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";

const web = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const APP = path.join(web, "src", "app");
const HELPERS =
  /\b(pageMetadata|localizedPageMetadata|postMetadata|profileMetadata|eventMetadata|cardImage)\b/;

export function pagesOf(dir) {
  const out = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) out.push(...pagesOf(full));
    else if (entry.name === "page.tsx") out.push(full);
  }
  return out;
}

const routeOf = (file, app) => {
  const rel = path.relative(app, path.dirname(file)).split(path.sep).join("/");
  return rel ? `/${rel}` : "/";
};

function layoutsAbove(file, app) {
  const sources = [];
  for (
    let dir = path.dirname(file);
    dir.startsWith(app);
    dir = path.dirname(dir)
  ) {
    const layout = path.join(dir, "layout.tsx");
    if (fs.existsSync(layout)) sources.push(fs.readFileSync(layout, "utf8"));
    if (dir === app) break;
  }
  return sources;
}

export function check({
  app = APP,
  table,
  files = pagesOf(app),
  read = (f) => fs.readFileSync(f, "utf8"),
}) {
  const findings = [];
  const isPublic = new Set([...table.public.static, ...table.public.dynamic]);
  const redirects = new Set(table.redirect);
  const seen = new Set();
  for (const file of files) {
    const route = routeOf(file, app);
    const source = read(file);
    seen.add(route);
    if (isPublic.has(route)) {
      if (
        !/generateMetadata|export const metadata/.test(source) ||
        !HELPERS.test(source + sibling(file, read))
      )
        findings.push(
          `${route}: public page without title, description, canonical and card metadata`,
        );
      if (/index:\s*false/.test(source))
        findings.push(`${route}: public page carries noindex`);
    } else if (redirects.has(route)) {
      continue;
    } else if (
      table.private.some((p) => route === p || route.startsWith(`${p}/`))
    ) {
      const carried = [source, ...layoutsAbove(file, app)].some((s) =>
        /index:\s*false/.test(s),
      );
      if (!carried && !/\bredirect\(/.test(source))
        findings.push(`${route}: private page without noindex`);
    } else {
      findings.push(
        `${route}: not in src/lib/seo-routes.json (public, redirect or private)`,
      );
    }
  }
  for (const route of [...isPublic, ...redirects])
    if (!seen.has(route))
      findings.push(`${route}: listed in seo-routes.json but has no page`);
  return findings;
}

// A page may build its metadata in a sibling file (profile-metadata.ts, post-metadata.ts).
function sibling(file, read) {
  const dir = path.dirname(file);
  if (!fs.existsSync(dir)) return "";
  return fs
    .readdirSync(dir)
    .filter((n) => /metadata\.ts$/.test(n))
    .map((n) => read(path.join(dir, n)))
    .join("\n");
}

function sourcesUnder(dir) {
  return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
    const full = path.join(dir, e.name);
    if (e.isDirectory()) return sourcesUnder(full);
    return /\.(ts|tsx|mjs)$/.test(e.name) && !/\.test\./.test(e.name)
      ? [full]
      : [];
  });
}

function selfTest(table) {
  const plant = (name, route, source, expectFragment) => {
    const file = path.join("/x/app", route, "page.tsx");
    const found = check({
      app: "/x/app",
      table,
      files: [file],
      read: () => source,
    }).filter((f) => !f.includes("has no page"));
    if (!found.some((f) => f.includes(expectFragment))) {
      console.error(`self-test: ${name} was not caught`);
      process.exit(3);
    }
  };
  plant(
    "an unclassified route",
    "/brand-new",
    "export default 1",
    "not in src/lib/seo-routes.json",
  );
  plant(
    "a public page without metadata",
    "/support",
    "export default 1",
    "public page without",
  );
  plant(
    "a public page with noindex",
    "/support",
    "export function generateMetadata(){return pageMetadata()} robots:{index:false}",
    "carries noindex",
  );
  plant(
    "a private page without noindex",
    "/signin",
    "export default 1",
    "private page without noindex",
  );
  console.log("check-seo self-test: all four plants caught");
}

const table = JSON.parse(
  fs.readFileSync(path.join(web, "src/lib/seo-routes.json"), "utf8"),
);
if (process.argv.includes("--self-test")) {
  selfTest(table);
} else if (import.meta.url === `file://${process.argv[1]}`) {
  const pages = pagesOf(APP);
  const findings = check({ table });
  const robots = fs.readFileSync(path.join(APP, "robots.ts"), "utf8");
  const sitemap = fs.readFileSync(path.join(APP, "sitemap.ts"), "utf8");
  if (!robots.includes("seo-routes.json"))
    findings.push("robots.ts does not read seo-routes.json");
  if (!/publicIndexRepo/.test(sitemap))
    findings.push("sitemap.ts does not list the public index");
  // A server-side file read under public/ makes output tracing copy that file into .next/standalone/public, and a
  // standalone server that finds a partial public folder 404s every other public file (staging, 17 Dec 2026).
  for (const file of sourcesUnder(path.join(web, "src")))
    if (
      /process\.cwd\(\)[^\n]*["'`]public["'`]|["'`]public["'`][^\n]*process\.cwd\(\)/.test(
        fs.readFileSync(file, "utf8"),
      )
    )
      findings.push(
        `${path.relative(web, file)}: reads public/ at run time (inline the asset instead)`,
      );
  if (findings.length) {
    console.error(
      `check-seo: ${findings.length} finding(s)\n${findings.join("\n")}`,
    );
    process.exit(3);
  }
  console.log(
    `check-seo: ${pages.length} routes classified, robots and sitemap wired`,
  );
}
