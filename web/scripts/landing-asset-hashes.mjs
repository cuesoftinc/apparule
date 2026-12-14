// Every /landing/ URL the site asks for carries its file's content hash as ?v= (src/lib/landing-asset.ts).
//
// The server's ETag for a public file is its size and its modified time, and the deploy stamps every file
// with the same time (1980-01-01), so a changed file of the same size keeps its ETag: the CDN and browsers
// revalidate, are told nothing changed, and keep the old bytes (garment-motion.bin, Dec 2026). A ?v= of
// the file's own hash is a new URL, so a new cache entry, the moment its bytes change.
//
// This script keeps src/lib/landing-asset-hashes.json, the hash of every file under public/landing, and
// fails the build when:
//   1. a file's bytes changed but its hash (so its URL) did not, or a file was added or removed;
//   2. a /landing/ path in src reaches the page without going through landingAsset(), so it has no ?v=;
//   3. a show file on the R2 media host (EVENTS_DIR, src/components/landing/media.ts) is named without
//      revised(), whose EVENTS_REV scripts/upload-landing-media.sh rewrites on every upload.
//
// After changing a file under public/landing:
//   npm run landing-assets
import { createHash } from "node:crypto";
import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join, relative, sep } from "node:path";

const WEB = new URL("../", import.meta.url).pathname;
const PUBLIC = join(WEB, "public");
const LANDING = join(PUBLIC, "landing");
const SRC = join(WEB, "src");
const MANIFEST = join(SRC, "lib", "landing-asset-hashes.json");
const HELPER = join(SRC, "lib", "landing-asset.ts");
// media.ts falls back to "/landing" as the R2 media base when NEXT_PUBLIC_MEDIA_URL is unset; its URLs
// are versioned by revised(), checked below
const MEDIA = join(SRC, "components", "landing", "media.ts");
// ten hex digits (40 bits) tell apart every version a file will ever have
export const HASH_LENGTH = 10;

function files(dir) {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) return files(path);
    // the licence notes sit beside the models and are never fetched
    return entry.name.startsWith(".") || entry.name.endsWith(".md")
      ? []
      : [path];
  });
}

export function hashes() {
  const out = {};
  for (const path of files(LANDING).sort()) {
    const url = "/" + relative(PUBLIC, path).split(sep).join("/");
    out[url] = createHash("sha256")
      .update(readFileSync(path))
      .digest("hex")
      .slice(0, HASH_LENGTH);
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

/**
 * Every string or template literal in src that names a /landing/ file or folder and is not the argument of
 * landingAsset(). A folder constant (`const CLIP_DIR = "/landing/clips"`) is allowed when each of its uses
 * in the file opens a landingAsset(`${CLIP_DIR}/...`) argument.
 */
export function bareLandingPaths() {
  const literal = /(["'`])(\/landing(?:\/[^"'`\n]*)?)\1/g;
  const files = sources(SRC).filter((path) => path !== HELPER);
  const texts = new Map(
    files.map((path) => [path, readFileSync(path, "utf8")]),
  );
  const bare = [];
  for (const [path, text] of texts) {
    const file = relative(WEB, path);
    for (const use of text.matchAll(/`\$\{EVENTS_DIR\}[^`]*`/g))
      if (!text.slice(0, use.index).trimEnd().endsWith("revised("))
        bare.push(`${file}: ${use[0]} is a show file without revised()`);
    if (path === MEDIA) continue;
    for (const match of text.matchAll(literal)) {
      const lineStart = text.lastIndexOf("\n", match.index) + 1;
      if (/^\s*(\/\/|\*|\/\*)/.test(text.slice(lineStart, match.index)))
        continue;
      const before = text.slice(0, match.index).trimEnd();
      if (before.endsWith("landingAsset(")) continue;
      // a folder (no file extension) held in a constant: every use anywhere in src must open a
      // landingAsset(`${NAME}/...`) argument
      const folder = /(?:const|let)\s+([A-Z][A-Z0-9_]*)\s*=\s*$/.exec(before);
      const isFolder = !(match[2].split("/").pop() ?? "").includes(".");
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
            if (!head.trimEnd().endsWith("landingAsset(`${")) unwrapped++;
          }
        if (unwrapped > 0)
          bare.push(
            `${file}: ${name} (${match[2]}) is used outside landingAsset()`,
          );
        continue;
      }
      bare.push(`${file}: ${match[2]}`);
    }
  }
  return bare;
}

function main() {
  const current = hashes();
  if (process.argv.includes("--write")) {
    writeFileSync(MANIFEST, JSON.stringify(current, null, 2) + "\n");
    console.log(
      `landing assets: ${Object.keys(current).length} hashes written to ${relative(WEB, MANIFEST)}`,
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
      problems.push(`${url} is listed but no longer in public/landing`);
  if (problems.length)
    problems.push("run `npm run landing-assets` and commit the hashes");
  for (const bare of bareLandingPaths())
    problems.push(
      `${bare}: wrap it in landingAsset() (or revised() for a show file) so its URL changes with the file`,
    );
  if (problems.length) {
    console.error(
      "Landing assets check failed (a stale /landing file would stay cached on the CDN):\n  " +
        problems.join("\n  "),
    );
    process.exit(1);
  }
  console.log(
    `landing assets: ${Object.keys(current).length} files, every URL carries its content hash`,
  );
}

if (process.argv[1] === new URL(import.meta.url).pathname) main();
