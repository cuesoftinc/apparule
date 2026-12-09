// Fails when user-facing English sits outside the catalog:
//   1. a JSX text literal, a user-facing string attribute or a string branch
//      of a JSX expression (use t());
//   2. a string held in a UI property of an object (a label table, a status
//      map, an empty-state copy): mark it N_("English") so the screen shows
//      the catalog's text;
//   3. a t() or N_() whose English is not in the catalog.
// Brand names and the landing's locked copy are listed below. Run from web/.
// `--list` prints every finding with its line.
import { readdirSync, readFileSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import ts from "typescript";

const ROOT = join(process.cwd(), "src");
const LIST = process.argv.includes("--list");
const ATTRS = new Set([
  "title",
  "label",
  "placeholder",
  "aria-label",
  "alt",
  "aria-description",
]);
// Properties of an object that a screen shows as text.
const UI_PROPS = new Set([
  "label",
  "subtitle",
  "body",
  "line",
  "text",
  "cta",
  "hint",
  "heading",
  "caption",
  "sub",
  "backLabel",
  "detail",
  "description",
  "helper",
  "placeholder",
  "title",
  "message",
  "action",
  "none",
  "pending",
  "active",
  "hide",
  "declined",
  "cancelled",
  "refunded",
  "needs_info",
  "front",
  "side",
  "feature",
  "ctaLabel",
]);
// Locked copy (the owner's wording), non-UI code and test data.
const SKIP = [
  "components/landing/",
  "app/docs/",
  "app/child-safety/",
  "app/dev/",
  "data/",
  "mocks/",
  "generated/",
  "app/api/",
  "fixtures",
  "test-utils",
  "lib/currencies",
  "i18n/",
  // Site metadata (tab titles, the description) and the TEST_MODE sign-in stub.
  "app/manifest.ts",
  "post-metadata.ts",
  "auth/test-mode-provider.ts",
];
// Page titles and the site description are set through Next metadata.
const METADATA_NAMES = /^(metadata|viewport)$/;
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
  "UTC",
  "GitHub",
  "Discord",
  "CueLABS™",
]);
const en = JSON.parse(
  readFileSync(join(process.cwd(), "src/i18n/messages/en.json"), "utf8"),
);
const known = new Set([...Object.keys(en), ...Object.values(en)]);

function files(dir) {
  return readdirSync(dir).flatMap((name) => {
    const p = join(dir, name);
    if (statSync(p).isDirectory()) return files(p);
    return /\.tsx?$/.test(name) && !/\.test\./.test(name) ? [p] : [];
  });
}

const speakable = (text) =>
  /\p{L}{2,}/u.test(text) &&
  !BRAND.has(text.trim()) &&
  !/@keyframes/.test(text) &&
  !(/[-:[\]]/.test(text) && !/[A-Z]/.test(text)) &&
  // a key or a code (remove_message, webMatchDevice), or a unit (cm)
  !/^[a-z]+(_[a-z]+)+$|^[a-z]+([A-Z][a-z0-9]*)+$|^[a-z]{1,3}$/.test(text);
const isString = (e) =>
  ts.isStringLiteral(e) || ts.isNoSubstitutionTemplateLiteral(e);

// The words a JSX expression would show without t(): string branches of a
// conditional, a || / ?? / && fallback or a template's literal parts.
function words(e) {
  if (!e) return false;
  if (
    ts.isParenthesizedExpression(e) ||
    ts.isAsExpression(e) ||
    ts.isNonNullExpression(e)
  )
    return words(e.expression);
  if (isString(e)) return speakable(e.text);
  if (ts.isTemplateExpression(e))
    return [e.head.text, ...e.templateSpans.map((x) => x.literal.text)].some(
      speakable,
    );
  if (ts.isConditionalExpression(e))
    return words(e.whenTrue) || words(e.whenFalse);
  if (ts.isBinaryExpression(e)) {
    const k = e.operatorToken.kind;
    if (
      k === ts.SyntaxKind.BarBarToken ||
      k === ts.SyntaxKind.QuestionQuestionToken
    )
      return words(e.left) || words(e.right);
    if (k === ts.SyntaxKind.AmpersandAmpersandToken) return words(e.right);
  }
  return false;
}

const findings = [];
const unknownText = [];
let scanned = 0;
for (const file of files(ROOT)) {
  const rel = relative(ROOT, file);
  if (SKIP.some((d) => rel.includes(d))) continue;
  scanned += 1;
  const sf = ts.createSourceFile(
    file,
    readFileSync(file, "utf8"),
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  const note = (node, text) =>
    findings.push(
      `${rel}:${sf.getLineAndCharacterOfPosition(node.getStart()).line + 1}  ${text.replace(/\s+/g, " ").trim().slice(0, 80)}`,
    );
  const inMetadata = (node) => {
    for (let p = node.parent; p; p = p.parent) {
      if (ts.isVariableDeclaration(p) && METADATA_NAMES.test(p.name.getText()))
        return true;
      if (
        ts.isFunctionDeclaration(p) &&
        /^generate(Metadata|Viewport)$/.test(p.name?.text ?? "")
      )
        return true;
    }
    return false;
  };
  const visit = (node) => {
    if (ts.isJsxText(node) && speakable(node.text.replace(/\s+/g, " ").trim()))
      note(node, node.text);
    if (
      ts.isJsxAttribute(node) &&
      ATTRS.has(node.name.getText()) &&
      node.initializer &&
      ts.isStringLiteral(node.initializer) &&
      speakable(node.initializer.text)
    )
      note(node, node.initializer.text);
    if (ts.isJsxExpression(node) && node.expression) {
      const parent = node.parent;
      const isChild = ts.isJsxElement(parent) || ts.isJsxFragment(parent);
      const isAttr =
        ts.isJsxAttribute(parent) && ATTRS.has(parent.name.getText());
      if ((isChild || isAttr) && words(node.expression))
        note(node, node.expression.getText());
    }
    if (
      ts.isPropertyAssignment(node) &&
      (ts.isIdentifier(node.name) || ts.isStringLiteral(node.name)) &&
      UI_PROPS.has(node.name.text) &&
      isString(node.initializer) &&
      speakable(node.initializer.text) &&
      node.initializer.text === node.initializer.text.trim() &&
      !inMetadata(node)
    )
      note(node, `${node.name.text}: ${node.initializer.text}`);
    if (
      ts.isCallExpression(node) &&
      ts.isIdentifier(node.expression) &&
      ["t", "N_"].includes(node.expression.text) &&
      node.arguments.length
    ) {
      const first = node.arguments[0];
      const texts = [];
      const collect = (e) => {
        if (ts.isParenthesizedExpression(e)) collect(e.expression);
        else if (isString(e)) texts.push(e.text);
        else if (ts.isConditionalExpression(e)) {
          collect(e.whenTrue);
          collect(e.whenFalse);
        }
      };
      collect(first);
      const key =
        node.arguments[1] && isString(node.arguments[1])
          ? node.arguments[1].text
          : null;
      for (const text of texts)
        if (!known.has(text) && !(key && known.has(key)))
          unknownText.push(`${rel}: ${node.expression.text}("${text}")`);
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);
}
if (scanned < 300) {
  console.error(`i18n literals: read only ${scanned} files`);
  process.exit(1);
}
console.log(
  `i18n literals: ${findings.length} left (${scanned} files scanned)`,
);
if (LIST || findings.length) for (const f of findings) console.error(f);
for (const u of unknownText) console.error(`not in the catalog: ${u}`);
if (findings.length || unknownText.length) process.exit(3);
