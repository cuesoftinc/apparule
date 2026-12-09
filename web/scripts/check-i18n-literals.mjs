// Fails when a JSX text literal or a user-facing string attribute sits outside
// the catalog. Strings must go through t(); the allowlist below holds brand
// names and the landing's locked copy. Run from web/.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import ts from "typescript";

const ROOT = join(process.cwd(), "src");
const ATTRS = new Set([
  "title",
  "label",
  "placeholder",
  "aria-label",
  "alt",
  "aria-description",
]);
// Locked copy and brand: whole directories the owner's wording governs.
const LOCKED_DIRS = [
  "components/landing/",
  "app/docs/",
  "app/child-safety/",
  "app/dev/",
  "data/",
];
const BRAND = new Set([
  "Apparule",
  "Cuesoft",
  "Google",
  "Apple",
  "Paystack",
  "Stripe",
  "WhatsApp",
  "SMS",
  "PDF",
  "CSV",
  "Cueprise",
]);
const en = JSON.parse(
  readFileSync(join(process.cwd(), "src/i18n/messages/en.json"), "utf8"),
);
const known = new Set([...Object.keys(en), ...Object.values(en)]);
const unknown = [];
const baseline = JSON.parse(
  readFileSync(
    join(process.cwd(), "scripts/i18n-literals.baseline.json"),
    "utf8",
  ),
);

function files(dir) {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) return files(p);
    return /\.tsx$/.test(name) && !/\.test\./.test(name) ? [p] : [];
  });
}

const speakable = (text) =>
  /\p{L}{2,}/u.test(text) &&
  !BRAND.has(text.trim()) &&
  !/@keyframes/.test(text);
// The words a JSX expression would show without t(): string branches of a
// conditional, a || / ?? / && fallback or a template's literal parts. Calls,
// names and property reads are not looked into.
function words(e) {
  if (!e) return 0;
  if (
    ts.isParenthesizedExpression(e) ||
    ts.isAsExpression(e) ||
    ts.isNonNullExpression(e)
  )
    return words(e.expression);
  if (ts.isStringLiteral(e) || ts.isNoSubstitutionTemplateLiteral(e))
    return speakable(e.text) ? 1 : 0;
  if (ts.isTemplateExpression(e)) {
    const parts = [e.head.text, ...e.templateSpans.map((x) => x.literal.text)];
    return parts.some((x) => speakable(x)) ? 1 : 0;
  }
  if (ts.isConditionalExpression(e))
    return words(e.whenTrue) + words(e.whenFalse);
  if (ts.isBinaryExpression(e)) {
    const k = e.operatorToken.kind;
    if (
      k === ts.SyntaxKind.BarBarToken ||
      k === ts.SyntaxKind.QuestionQuestionToken
    )
      return words(e.left) + words(e.right);
    if (k === ts.SyntaxKind.AmpersandAmpersandToken) return words(e.right);
  }
  return 0;
}
const found = {};
let scanned = 0;
for (const file of files(ROOT)) {
  const rel = relative(ROOT, file);
  if (LOCKED_DIRS.some((d) => rel.startsWith(d))) continue;
  scanned += 1;
  const sf = ts.createSourceFile(
    file,
    readFileSync(file, "utf8"),
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  let n = 0;
  const visit = (node) => {
    if (ts.isJsxText(node) && speakable(node.text.replace(/\s+/g, " ").trim()))
      n += 1;
    if (
      ts.isJsxAttribute(node) &&
      ATTRS.has(node.name.getText()) &&
      node.initializer &&
      ts.isStringLiteral(node.initializer) &&
      speakable(node.initializer.text)
    )
      n += 1;
    if (ts.isJsxExpression(node) && node.expression) {
      const parent = node.parent;
      const isChild = ts.isJsxElement(parent) || ts.isJsxFragment(parent);
      const isAttr =
        ts.isJsxAttribute(parent) && ATTRS.has(parent.name.getText());
      if (isChild || isAttr) n += words(node.expression);
    }
    if (
      ts.isCallExpression(node) &&
      ts.isIdentifier(node.expression) &&
      node.expression.text === "t" &&
      node.arguments.length
    ) {
      const first = node.arguments[0];
      const texts = [];
      const collect = (e) => {
        if (ts.isParenthesizedExpression(e)) collect(e.expression);
        else if (ts.isStringLiteral(e) || ts.isNoSubstitutionTemplateLiteral(e))
          texts.push(e.text);
        else if (ts.isConditionalExpression(e)) {
          collect(e.whenTrue);
          collect(e.whenFalse);
        }
      };
      collect(first);
      for (const text of texts)
        if (!known.has(text)) unknown.push(`${rel}: t("${text}")`);
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);
  if (n) found[rel] = n;
}
const total = Object.values(found).reduce((a, b) => a + b, 0);
if (process.argv.includes("--write")) {
  console.log(
    JSON.stringify({ total, files: Object.keys(found).length, scanned }),
  );
  process.exit(0);
}
if (scanned < 300) {
  console.error(`i18n literals: read only ${scanned} files`);
  process.exit(1);
}
if (unknown.length) {
  for (const u of unknown) console.error(`not in the catalog: ${u}`);
  process.exit(3);
}
const worse = Object.entries(found).filter(([f, n]) => n > (baseline[f] ?? 0));
console.log(
  `i18n literals: ${total} left in ${Object.keys(found).length} files (${scanned} scanned)`,
);
if (worse.length) {
  for (const [f, n] of worse)
    console.error(`${f}: ${n} literal(s), allowed ${baseline[f] ?? 0}`);
  process.exit(3);
}
