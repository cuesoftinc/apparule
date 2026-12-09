// Fails when a JSX text literal or a user-facing string attribute sits outside
// the catalog. Strings must go through t(); the allowlist below holds brand
// names and the landing's locked copy. Run from web/.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import ts from "typescript";

const ROOT = join(process.cwd(), "src");
const ATTRS = new Set(["title", "label", "placeholder", "aria-label", "alt", "aria-description"]);
// Locked copy and brand: whole directories the owner's wording governs.
const LOCKED_DIRS = ["components/landing/", "app/docs/", "app/child-safety/", "app/dev/", "data/"];
const BRAND = new Set(["Apparule", "Cuesoft", "Google", "Apple", "Paystack", "Stripe", "WhatsApp", "SMS", "PDF", "CSV", "Cueprise"]);
const baseline = JSON.parse(readFileSync(join(process.cwd(), "scripts/i18n-literals.baseline.json"), "utf8"));

function files(dir) {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) return files(p);
    return /\.tsx$/.test(name) && !/\.test\./.test(name) ? [p] : [];
  });
}

const speakable = (text) => /\p{L}{2,}/u.test(text) && !BRAND.has(text.trim());
const found = {};
let scanned = 0;
for (const file of files(ROOT)) {
  const rel = relative(ROOT, file);
  if (LOCKED_DIRS.some((d) => rel.startsWith(d))) continue;
  scanned += 1;
  const sf = ts.createSourceFile(file, readFileSync(file, "utf8"), ts.ScriptTarget.Latest, true, ts.ScriptKind.TSX);
  let n = 0;
  const visit = (node) => {
    if (ts.isJsxText(node) && speakable(node.text.replace(/\s+/g, " ").trim())) n += 1;
    if (ts.isJsxAttribute(node) && ATTRS.has(node.name.getText()) && node.initializer && ts.isStringLiteral(node.initializer) && speakable(node.initializer.text)) n += 1;
    ts.forEachChild(node, visit);
  };
  visit(sf);
  if (n) found[rel] = n;
}
const total = Object.values(found).reduce((a, b) => a + b, 0);
if (process.argv.includes("--write")) {
  console.log(JSON.stringify({ total, files: Object.keys(found).length, scanned }));
  process.exit(0);
}
if (scanned < 300) { console.error(`i18n literals: read only ${scanned} files`); process.exit(1); }
const worse = Object.entries(found).filter(([f, n]) => n > (baseline[f] ?? 0));
console.log(`i18n literals: ${total} left in ${Object.keys(found).length} files (${scanned} scanned)`);
if (worse.length) {
  for (const [f, n] of worse) console.error(`${f}: ${n} literal(s), allowed ${baseline[f] ?? 0}`);
  process.exit(3);
}
