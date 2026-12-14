// A /landing/ file's ETag is its size and the deploy's fixed modified time, so a changed file of the same
// size looks unchanged to the CDN and to browsers. Every /landing/ URL therefore carries its file's content
// hash as ?v=, from landing-asset-hashes.json (scripts/landing-asset-hashes.mjs, checked in lint and before
// the build): a changed file is a new URL the moment it ships.
import HASHES from "./landing-asset-hashes.json";

const hashes: Readonly<Record<string, string>> = HASHES;

/**
 * A /landing/ file's URL with its content hash. A path with no file under public/landing throws in
 * development and tests; a production page keeps the bare path (a missing file, not a broken page).
 */
export function landingAsset(path: string): string {
  const hash = hashes[path];
  if (hash) return `${path}?v=${hash}`;
  if (process.env.NODE_ENV !== "production")
    throw new Error(`landingAsset: no file at public${path}`);
  return path;
}
