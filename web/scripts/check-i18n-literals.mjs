// Fails when user-facing English sits outside the catalog:
//   1. a JSX text literal, a user-facing string attribute or a string branch
//      of a JSX expression (use t());
//   2. a string held in a UI property of an object (a label table, a status
//      map, an empty-state copy): mark it N_("English") so the screen shows
//      the catalog's text;
//   3. a t() or N_() whose English is not in the catalog.
// Brand names are listed below. Run from web/.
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
  "app/docs/",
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
  "event-metadata.ts",
  // The link cards are drawn images in English, like the default card.
  "app/og/",
  "lib/og/",
  "auth/test-mode-provider.ts",
  // Number, unit and relative-time forms (English behind isEnglish(), Intl
  // otherwise) and the server-log wording of the client-address check.
  "lib/format.ts",
  "lib/height.ts",
  "lib/weight.ts",
  "lib/client-address.ts",
  "ui/brandArt.ts",
];
// The landing's files that hold the public pages' copy: scanned in spite of the landing's locked copy.
const PUBLIC_PAGES = [
  "components/landing/PrivacyPage.tsx",
  "components/landing/SupportPage.tsx",
  "components/landing/DeleteAccountPage.tsx",
  "components/landing/ChildSafetyPage.tsx",
  "components/landing/PublicPage.tsx",
  "components/landing/PublicParts.tsx",
  "components/landing/public-pages-content.ts",
];
const skipped = (rel) =>
  !PUBLIC_PAGES.some((p) => rel.endsWith(p.replace("components/", ""))) &&
  SKIP.some((d) => rel.includes(d));
// Page titles and the site description are set through Next metadata.
// JSX attributes that never carry words for the reader.
const NON_TEXT_ATTRS =
  /^(className|class|href|src|srcSet|id|key|type|name|role|htmlFor|rel|target|method|autoComplete|inputMode|tone|kind|variant|size|color|icon|as|style|d|fill|stroke|viewBox|xmlns|data-.*|aria-(?!label$|description$).*|value|pattern|accept|sizes|loading|decoding|fetchPriority|crossOrigin|referrerPolicy|controlsList|testId|context|align|side|mode|layout|shape|status|phase|state|position|placement|direction|orientation|format|locale|lang|dir|inputType|enterKeyHint|capture|media|profile|surface|density|tab|route|pane|scope|field|unit|currency|country|code|slot|ref|width|height|transform|points|cx|cy|r|x|y|x1|x2|y1|y2|rx|ry|offset|stopColor|gradientUnits|preserveAspectRatio|clipRule|fillRule|strokeLinecap|strokeLinejoin|strokeWidth|opacity|filter|mask|clipPath|marker.*|font.*|text.*|dominantBaseline|textAnchor)$/;
// Properties that carry ids, routes, styles, analytics or logs, never words for the reader.
const NON_UI_PROPS =
  /^(id|key|slug|href|url|path|route|src|srcSet|className|class|type|name|kind|variant|tone|role|method|event|eventName|analytics|testId|selector|query|mime|accept|format|locale|lang|code|status|state|phase|scope|field|unit|currency|country|icon|as|style|color|font.*|value|values|alt_en|data-.*|aria-(?!label$|description$).*|model|provider|action_id|cacheKey|storageKey|queryKey|logMessage|reason|level|op|operation|source|target|rel|env|header|headers|cache|mode|filter|sort|order|direction|size|width|height|template|prompt|systemPrompt|instruction|instructions|log|error_code|errorCode|trace|span|metric|tag|tags|label_en|dataset|designer|company|tech|venue|look|designers)$/;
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
  "Flutter app",
  "Next.js web",
  "Postgres",
  "Redis",
  "Kafka",
  "Brevo",
  "FCM",
  "Docker Compose",
  "Helm",
  // HTTP methods in the API client, never shown.
  "GET",
  "POST",
  "PUT",
  "PATCH",
  "DELETE",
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
  !/;|\s=\s|\+=/.test(text) &&
  !BRAND.has(text.trim()) &&
  !/@keyframes/.test(text) &&
  !(/[-:[\]]/.test(text) && !/[A-Z]/.test(text)) &&
  // a key or a code (remove_message, webMatchDevice), or a unit (cm)
  !/^[a-z]+(_[a-z]+)+$|^[a-z]+([A-Z][a-z0-9]*)+$|^[a-z]{1,3}$/.test(text);
// For text that is not JSX content: it has a capital or a space, and is no path.
const strict = (text) =>
  speakable(text) &&
  !/^\(.*\)$/.test(text) &&
  /[A-Z\s]/.test(text) &&
  !/^([/#]|https?:)/.test(text);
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
  if (isString(e)) return strict(e.text);
  if (ts.isTemplateExpression(e) && /^(\/|clamp\()/.test(e.head.text))
    return false;
  if (ts.isTemplateExpression(e))
    return [e.head.text, ...e.templateSpans.map((x) => x.literal.text)].some(
      (part) => speakable(part) && /[A-Z\s]/.test(part) && !/^[/#]/.test(part),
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
  if (skipped(rel)) continue;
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
  // The app's own English chrome names, quoted in the public pages' N_ templates.
  const inEnglishLabels = (node) => {
    for (let p = node.parent; p; p = p.parent)
      if (
        ts.isVariableDeclaration(p) &&
        /^(APP|WEB)_LABELS$/.test(p.name.getText())
      )
        return true;
    return false;
  };
  const visit = (node) => {
    if (ts.isJsxText(node) && speakable(node.text.replace(/\s+/g, " ").trim()))
      note(node, node.text);
    if (
      ts.isJsxAttribute(node) &&
      node.initializer &&
      ts.isStringLiteral(node.initializer) &&
      !NON_TEXT_ATTRS.test(node.name.getText()) &&
      speakable(node.initializer.text) &&
      (ATTRS.has(node.name.getText()) || /[A-Z\s]/.test(node.initializer.text))
    )
      note(node, `${node.name.getText()}=${node.initializer.text}`);
    if (ts.isJsxExpression(node) && node.expression) {
      const parent = node.parent;
      const isChild = ts.isJsxElement(parent) || ts.isJsxFragment(parent);
      const isAttr =
        ts.isJsxAttribute(parent) &&
        !NON_TEXT_ATTRS.test(parent.name.getText());
      if ((isChild || isAttr) && words(node.expression))
        note(node, node.expression.getText());
    }
    // A table of words keyed by id: { requested: "Requested", quoted: "Quoted" }.
    if (ts.isObjectLiteralExpression(node) && !inMetadata(node)) {
      const words2 = node.properties.filter(
        (p) =>
          ts.isPropertyAssignment(p) &&
          isString(p.initializer) &&
          /^[A-Z][a-z]/.test(p.initializer.text) &&
          strict(p.initializer.text) &&
          !UI_PROPS.has(p.name.getText()) &&
          !["short", "long", "picker"].includes(p.name.getText()),
      );
      if (words2.length >= 2 && words2.length === node.properties.length)
        for (const p of words2)
          note(p, `${p.name.getText()}: ${p.initializer.text}`);
    }
    // Any other property holding a sentence or a Title Case phrase: a *_COPY
    // object, an option list: { note: "This picture is generated." }.
    if (
      ts.isPropertyAssignment(node) &&
      (ts.isIdentifier(node.name) || ts.isStringLiteral(node.name)) &&
      !UI_PROPS.has(node.name.text) &&
      !NON_UI_PROPS.test(node.name.text) &&
      isString(node.initializer) &&
      /^[A-Z][A-Za-z]*[\s,]+\S/.test(node.initializer.text) &&
      strict(node.initializer.text) &&
      node.initializer.text === node.initializer.text.trim() &&
      !inMetadata(node) &&
      !inEnglishLabels(node)
    )
      note(node, `${node.name.text}: ${node.initializer.text}`);
    if (
      (ts.isParameter(node) || ts.isBindingElement(node)) &&
      node.initializer &&
      isString(node.initializer) &&
      strict(node.initializer.text)
    )
      note(node, `default: ${node.initializer.text}`);
    // const title = cond ? "Looks" : "Looks for You"
    if (
      ts.isVariableDeclaration(node) &&
      node.initializer &&
      (ts.isConditionalExpression(node.initializer) ||
        ts.isBinaryExpression(node.initializer) ||
        ts.isTemplateExpression(node.initializer)) &&
      words(node.initializer)
    )
      note(node, `${node.name.getText()} = ${node.initializer.getText()}`);
    // export const NOTE = "Capture photos are deleted..."
    if (
      ts.isVariableDeclaration(node) &&
      node.initializer &&
      isString(node.initializer) &&
      /^[A-Z][A-Z0-9_]+$/.test(node.name.getText()) &&
      /\s/.test(node.initializer.text) &&
      strict(node.initializer.text)
    )
      note(node, `${node.name.getText()} = ${node.initializer.text}`);
    // const price = (tier) => (free ? "Free" : money)
    if (
      ts.isArrowFunction(node) &&
      !ts.isBlock(node.body) &&
      words(node.body) &&
      !inMetadata(node)
    )
      note(node, `=> ${node.body.getText()}`);
    // A helper that answers with words: return "Free"; return `Held ${n}`.
    if (
      ts.isReturnStatement(node) &&
      node.expression &&
      words(node.expression) &&
      !inMetadata(node)
    )
      note(node, `return ${node.expression.getText()}`);
    if (
      ts.isPropertyAssignment(node) &&
      (ts.isIdentifier(node.name) || ts.isStringLiteral(node.name)) &&
      UI_PROPS.has(node.name.text) &&
      !isString(node.initializer) &&
      words(node.initializer)
    )
      note(node, `${node.name.text}: ${node.initializer.getText()}`);
    if (
      ts.isPropertyAssignment(node) &&
      (ts.isIdentifier(node.name) || ts.isStringLiteral(node.name)) &&
      UI_PROPS.has(node.name.text) &&
      isString(node.initializer) &&
      strict(node.initializer.text) &&
      node.initializer.text === node.initializer.text.trim() &&
      !inMetadata(node)
    )
      note(node, `${node.name.text}: ${node.initializer.text}`);
    if (
      ts.isCallExpression(node) &&
      ts.isIdentifier(node.expression) &&
      ["t", "N_", "tNow"].includes(node.expression.text) &&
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
