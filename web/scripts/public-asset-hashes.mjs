// Every URL of a file under web/public carries the file's content hash as ?v= (src/lib/public-asset.ts).
//
// The server's ETag for a public file is its size and its modified time, and the deploy stamps every file
// with the same time (1980-01-01), so a changed file of the same size keeps its ETag: the CDN and browsers
// revalidate, are told nothing changed, and keep the old bytes (garment-motion.bin, Dec 2026). A ?v= of
// the file's own hash is a new URL, so a new cache entry, the moment its bytes change.
//
// This script keeps src/lib/public-asset-hashes.json, the hash of every file under public but the
// exemptions below, and fails the build when:
//   1. a file's bytes changed but its hash (so its URL) did not, or a file was added or removed;
//   2. a path to a public file in src reaches the page without publicAsset() (or its landing name,
//      landingAsset()), so it has no ?v=;
//   3. the email header in the API's email contract (api/common/contract/email/brand.json) does not carry
//      the hash of web/public/email/header*.png;
//   4. a show file on the R2 media host (EVENTS_DIR, src/components/landing/media.ts) is named without
//      revised(), whose EVENTS_REV scripts/upload-landing-media.sh rewrites on every upload.
//
// After changing a file under public:
//   npm run public-assets
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join, relative, sep } from "node:path";

const WEB = new URL("../", import.meta.url).pathname;
const PUBLIC = join(WEB, "public");
const SRC = join(WEB, "src");
const MANIFEST = join(SRC, "lib", "public-asset-hashes.json");
const HELPER = join(SRC, "lib", "public-asset.ts");
const BRAND = join(
  WEB,
  "..",
  "api",
  "common",
  "contract",
  "email",
  "brand.json",
);
// media.ts falls back to "/landing" as the R2 media base when NEXT_PUBLIC_MEDIA_URL is unset; its URLs
// are versioned by revised(), checked below
const MEDIA = join(SRC, "components", "landing", "media.ts");
const WRAPPERS = ["publicAsset(", "landingAsset("];
// ten hex digits (40 bits) tell apart every version a file will ever have
export const HASH_LENGTH = 10;

/**
 * Files whose URL other parties hold and that must never change (browsers, crawlers, app stores and the
 * operating systems' app-link checks ask for these exact paths), so they carry no hash. Next serves the
 * favicon, robots, manifest and sitemap from src/app today; listed here so one put under public stays bare.
 * The licence notes (*.md) beside the models are never fetched.
 */
export const EXEMPT = [
  /^\/favicon\.ico$/,
  /^\/robots\.txt$/,
  /^\/(manifest\.webmanifest|manifest\.json|site\.webmanifest)$/,
  /^\/sitemap(-\d+)?\.xml$/,
  /^\/\.well-known\//,
  /(^|\/)apple-app-site-association$/,
  /(^|\/)assetlinks\.json$/,
  /\.md$/,
];
const exempt = (url) => EXEMPT.some((re) => re.test(url));

function files(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return files(path);
    return entry.name === ".DS_Store" ? [] : [path];
  });
}

const urlOf = (path) => "/" + relative(PUBLIC, path).split(sep).join("/");
const hashOf = (bytes) =>
  createHash("sha256").update(bytes).digest("hex").slice(0, HASH_LENGTH);

export function hashes() {
  const out = {};
  for (const path of files(PUBLIC).sort()) {
    const url = urlOf(path);
    if (!exempt(url)) out[url] = hashOf(readFileSync(path));
  }
  return out;
}

function sources(dir) {
  return readdirSync(dir).flatMap((name) => {
    const path = join(dir, name);
    if (statSync(path).isDirectory()) return sources(path);
    return /\.(ts|tsx|css)$/.test(name) && !/\.test\.tsx?$/.test(name)
      ? [path]
      : [];
  });
}

const escape = (s) => s.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");

/**
 * Every string or template literal in src that names a file under public and is not the argument of
 * publicAsset() or landingAsset(). A path whose last part has no dot is a page route (/reels/following),
 * not a file. A folder constant (`const CLIP_DIR = "/landing/clips"`, a folder that exists under public) is
 * allowed when each of its uses anywhere in src opens a publicAsset(`${CLIP_DIR}/...`) argument.
 */
export function barePublicPaths() {
  const tops = readdirSync(PUBLIC, { withFileTypes: true })
    .filter((e) => e.name !== ".DS_Store" && !exempt(`/${e.name}`))
    .map((e) =>
      e.isDirectory() ? `${escape(e.name)}(?:\\/[^"'\`\\n]*)?` : escape(e.name),
    );
  const literal = new RegExp(`(["'\`])(\\/(?:${tops.join("|")}))\\1`, "g");
  const texts = new Map(
    sources(SRC)
      .filter((path) => path !== HELPER)
      .map((path) => [path, readFileSync(path, "utf8")]),
  );
  const wrapped = (head) => WRAPPERS.some((w) => head.trimEnd().endsWith(w));
  const bare = [];
  for (const [path, text] of texts) {
    const file = relative(WEB, path);
    for (const use of text.matchAll(/`\$\{EVENTS_DIR\}[^`]*`/g))
      if (!text.slice(0, use.index).trimEnd().endsWith("revised("))
        bare.push(`${file}: ${use[0]} is a show file without revised()`);
    if (path === MEDIA) continue;
    for (const match of text.matchAll(literal)) {
      const url = match[2];
      const lineStart = text.lastIndexOf("\n", match.index) + 1;
      if (/^\s*(\/\/|\*|\/\*)/.test(text.slice(lineStart, match.index)))
        continue;
      const before = text.slice(0, match.index);
      if (wrapped(before) || exempt(url)) continue;
      const folder = /(?:const|let)\s+([A-Z][A-Z0-9_]*)\s*=\s*$/.exec(before);
      let isFolder = false;
      try {
        isFolder = statSync(join(PUBLIC, url)).isDirectory();
      } catch {
        // not a folder under public
      }
      if (folder && isFolder) {
        const name = folder[1];
        let unwrapped = 0;
        for (const other of texts.values())
          for (const use of other.matchAll(new RegExp(`\\b${name}\\b`, "g"))) {
            const head = other.slice(0, use.index);
            const line = head.slice(head.lastIndexOf("\n") + 1);
            // its declarations and imports are not uses
            if (/\b(const|let)\s+$/.test(line) || /^\s*import\b/.test(line))
              continue;
            if (!WRAPPERS.some((w) => head.trimEnd().endsWith(`${w}\`\${`)))
              unwrapped++;
          }
        if (unwrapped > 0)
          bare.push(`${file}: ${name} (${url}) is used outside publicAsset()`);
        continue;
      }
      if (!(url.split("/").pop() ?? "").includes(".")) continue; // a page route
      bare.push(`${file}: ${url}`);
    }
  }
  return bare;
}

/** The email header URLs in the API's email contract, each with the hash of its file under public. */
export function staleEmailHeaders(current) {
  const brand = JSON.parse(readFileSync(BRAND, "utf8"));
  const stale = [];
  for (const url of [brand.header.light, brand.header.dark]) {
    const { pathname, search } = new URL(url);
    const want = current[pathname];
    if (!want) stale.push(`${url}: no file at web/public${pathname}`);
    else if (search !== `?v=${want}`)
      stale.push(`${url}: must end ?v=${want} (then run make email-golden)`);
  }
  return stale;
}

function main() {
  const current = hashes();
  if (process.argv.includes("--write")) {
    writeFileSync(MANIFEST, JSON.stringify(current, null, 2) + "\n");
    console.log(
      `public assets: ${Object.keys(current).length} hashes written to ${relative(WEB, MANIFEST)}`,
    );
    return;
  }
  const kept = JSON.parse(readFileSync(MANIFEST, "utf8"));
  const problems = [];
  for (const [url, hash] of Object.entries(current)) {
    if (!(url in kept))
      problems.push(`${url} is new and has no hash (no versioned URL)`);
    else if (kept[url] !== hash)
      problems.push(
        `${url} changed (now ${hash}) but its URL still carries ?v=${kept[url]}`,
      );
  }
  for (const url of Object.keys(kept))
    if (!(url in current))
      problems.push(`${url} is listed but no longer in public`);
  if (problems.length)
    problems.push("run `npm run public-assets` and commit the hashes");
  for (const bare of barePublicPaths())
    problems.push(
      `${bare}: wrap it in publicAsset() (or revised() for a show file) so its URL changes with the file`,
    );
  problems.push(...staleEmailHeaders(current));
  if (problems.length) {
    console.error(
      "Public assets check failed (a stale file would stay cached on the CDN):\n  " +
        problems.join("\n  "),
    );
    process.exit(1);
  }
  console.log(
    `public assets: ${Object.keys(current).length} files, every URL carries its content hash`,
  );
}

if (process.argv[1] === new URL(import.meta.url).pathname) main();
