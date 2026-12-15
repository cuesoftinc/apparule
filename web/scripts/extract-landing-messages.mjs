#!/usr/bin/env node
/**
 * Builds src/i18n/messages/en.landing.json: the part of the English catalog the home page can ask for. The
 * home route (issue 458) ships only this; the full catalog loads after the page has settled, or at once on any
 * other route (src/i18n/messages.ts).
 *
 * The set is read from the code, not picked by hand. Every module the home route can reach (static imports, and
 * import() too, from app/layout.tsx and app/page.tsx) is parsed with the TypeScript AST, and every string in it
 * (a literal, a template's fixed parts, JSX text) that is a catalog key, or the English text of one, puts that
 * entry in the set. A t() call whose first argument is not a literal is a dynamic lookup: it must be named in
 * DYNAMIC below (with the key prefixes it can ask for) or the script fails, so a landing component cannot gain
 * one unnoticed.
 *
 *   node scripts/extract-landing-messages.mjs           write the file
 *   node scripts/extract-landing-messages.mjs --check   fail when the file is stale or a dynamic lookup is new
 */
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import ts from "typescript";

const root = path.join(
  path.dirname(fileURLToPath(import.meta.url)),
  "..",
  "src",
);
const OUT = path.join(root, "i18n/messages/en.landing.json");
const ENTRIES = ["app/layout.tsx", "app/page.tsx"];
// Dynamic t()/tNow() lookups reachable from the home route. Key: "file: source of the first argument".
// Value: key prefixes the lookup may ask for (the catalog entries starting so ship with the page). A value
// that is English text needs none: the text is a literal elsewhere in the graph, and a miss shows it as it is.
const DYNAMIC = JSON.parse(
  fs.readFileSync(path.join(root, "i18n/landing-dynamic.json"), "utf8"),
);
const TRANSLATE = new Set(["t", "tNow"]);
const EXTENSIONS = ["", ".ts", ".tsx", "/index.ts", "/index.tsx"];
const SKIP = /(\.json$|\.css$|\.test\.|\.spec\.|\.generated\.|\.d\.ts$)/;

const catalog = JSON.parse(
  fs.readFileSync(path.join(root, "i18n/messages/en.json"), "utf8"),
);
const keys = Object.keys(catalog);
const firstKeyOf = new Map();
for (const key of keys)
  if (!firstKeyOf.has(catalog[key])) firstKeyOf.set(catalog[key], key);

function resolve(spec, from) {
  const base = spec.startsWith("@/")
    ? path.join(root, spec.slice(2))
    : spec.startsWith(".")
      ? path.resolve(path.dirname(from), spec)
      : null;
  if (!base) return null;
  for (const extension of EXTENSIONS) {
    const file = base + extension;
    if (fs.existsSync(file) && fs.statSync(file).isFile()) return file;
  }
  return null;
}

const wanted = new Set();
const prefixes = new Set();
const dynamicFound = new Map();
const seen = new Set();
const queue = ENTRIES.map((entry) => path.join(root, entry));
const rel = (file) => path.relative(root, file).split(path.sep).join("/");

let current = "";
const contribution = new Map();
function add(key) {
  if (!wanted.has(key)) {
    wanted.add(key);
    contribution.set(current, (contribution.get(current) ?? 0) + 1);
  }
}
function take(text) {
  const clean = text.replace(/\s+/g, " ").trim();
  if (clean === "") return;
  if (Object.hasOwn(catalog, clean)) add(clean);
  const first = firstKeyOf.get(clean);
  if (first !== undefined) add(first);
}

while (queue.length) {
  const file = queue.pop();
  if (seen.has(file) || SKIP.test(file)) continue;
  seen.add(file);
  current = rel(file);
  const source = fs.readFileSync(file, "utf8");
  const tree = ts.createSourceFile(
    file,
    source,
    ts.ScriptTarget.Latest,
    true,
    file.endsWith("x") ? ts.ScriptKind.TSX : ts.ScriptKind.TS,
  );
  const follow = (spec) => {
    const next = resolve(spec, file);
    if (next) queue.push(next);
  };
  const visit = (node) => {
    if (
      (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) &&
      node.moduleSpecifier &&
      ts.isStringLiteral(node.moduleSpecifier) &&
      !(ts.isImportDeclaration(node) && node.importClause?.isTypeOnly)
    )
      follow(node.moduleSpecifier.text);
    else if (
      ts.isCallExpression(node) &&
      node.expression.kind === ts.SyntaxKind.ImportKeyword &&
      node.arguments[0] &&
      ts.isStringLiteralLike(node.arguments[0])
    )
      follow(node.arguments[0].text);
    else if (ts.isStringLiteralLike(node)) take(node.text);
    else if (ts.isJsxText(node)) take(node.text);
    else if (ts.isTemplateExpression(node)) {
      take(node.head.text);
      for (const span of node.templateSpans) take(span.literal.text);
    }
    if (
      ts.isCallExpression(node) &&
      ts.isIdentifier(node.expression) &&
      TRANSLATE.has(node.expression.text) &&
      node.arguments[0] &&
      !ts.isStringLiteralLike(node.arguments[0])
    ) {
      const id = `${rel(file)}: ${node.arguments[0].getText(tree).replace(/\s+/g, " ")}`;
      dynamicFound.set(id, true);
      if (ts.isTemplateExpression(node.arguments[0]))
        prefixes.add(node.arguments[0].head.text);
    }
    ts.forEachChild(node, visit);
  };
  visit(tree);
}

const problems = [];
for (const id of dynamicFound.keys()) {
  if (!Object.hasOwn(DYNAMIC, id))
    problems.push(
      `a dynamic lookup the home route reaches is not in src/i18n/landing-dynamic.json: ${id}`,
    );
}
for (const id of Object.keys(DYNAMIC))
  if (!dynamicFound.has(id))
    problems.push(`landing-dynamic.json names a lookup that is gone: ${id}`);
for (const list of Object.values(DYNAMIC))
  for (const prefix of list)
    for (const key of keys) if (key.startsWith(prefix)) wanted.add(key);
for (const prefix of prefixes)
  if (prefix.length > 2)
    for (const key of keys) if (key.startsWith(prefix)) wanted.add(key);

if (process.argv.includes("--why"))
  console.log([...contribution].sort((a, b) => b[1] - a[1]).slice(0, 15));
const subset = {};
for (const key of keys) if (wanted.has(key)) subset[key] = catalog[key];
const text = JSON.stringify(subset, null, 2) + "\n";

if (process.argv.includes("--list")) {
  for (const id of dynamicFound.keys()) console.log(id);
}
if (process.argv.includes("--check")) {
  const current = fs.existsSync(OUT) ? fs.readFileSync(OUT, "utf8") : "";
  if (current !== text)
    problems.push(
      "src/i18n/messages/en.landing.json is stale: run `npm run i18n:landing`",
    );
  if (problems.length) {
    console.error(problems.join("\n"));
    process.exit(1);
  }
  console.log(
    `landing catalog ok: ${Object.keys(subset).length} of ${keys.length} entries, ${seen.size} modules`,
  );
} else {
  if (problems.length && !process.argv.includes("--list")) {
    console.error(problems.join("\n"));
    process.exit(1);
  }
  fs.writeFileSync(OUT, text);
  console.log(
    `${Object.keys(subset).length} of ${keys.length} entries, ${seen.size} modules, ${dynamicFound.size} dynamic lookups`,
  );
}
