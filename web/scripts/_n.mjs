import { readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { join, relative } from "node:path";
import ts from "typescript";
const WRITE = process.argv.includes("--write");
const TR = WRITE ? JSON.parse(readFileSync(process.env.TR, "utf8")) : {};
const en = JSON.parse(readFileSync("src/i18n/messages/en.json", "utf8"));
const vals = new Set(Object.values(en));
const files = (d) =>
  readdirSync(d).flatMap((n) => {
    const p = join(d, n);
    return statSync(p).isDirectory()
      ? files(p)
      : /\.tsx?$/.test(n) && !/\.test\./.test(n)
        ? [p]
        : [];
  });
const SKIP = [
  "components/landing/",
  "app/docs/",
  "app/child-safety/",
  "app/dev/",
  "data/",
  "i18n/",
  "mocks/",
  "generated/",
  "app/api/",
  "fixtures",
  "test-utils",
  "lib/currencies",
];
const P = new Set([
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
const speak = (x) =>
  /\p{L}{2,}/u.test(x) &&
  /[A-Za-z]/.test(x) &&
  !/[{};]|^[#/]|^https?:|^[a-z][\w.-]*$/.test(x) &&
  !(/[-:\[\]]/.test(x) && !/[A-Z]/.test(x)) &&
  x === x.trim();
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
]);
const REG = new Map();
let n = 0,
  perFile = {};
for (const f of files("src")) {
  const rel = relative("src", f);
  if (SKIP.some((d) => rel.includes(d))) continue;
  const src = readFileSync(f, "utf8");
  const sf = ts.createSourceFile(
    f,
    src,
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  const edits = [];
  const inMeta = (node) => {
    for (let p = node.parent; p; p = p.parent) {
      if (
        ts.isVariableDeclaration(p) &&
        /^(metadata|viewport)$/.test(p.name.getText())
      )
        return true;
      if (
        ts.isFunctionDeclaration(p) &&
        /^generate(Metadata|Viewport)$/.test(p.name?.text ?? "")
      )
        return true;
    }
    return false;
  };
  const v = (node) => {
    if (
      ts.isPropertyAssignment(node) &&
      (ts.isIdentifier(node.name) || ts.isStringLiteral(node.name)) &&
      P.has(node.name.text) &&
      (ts.isStringLiteral(node.initializer) ||
        ts.isNoSubstitutionTemplateLiteral(node.initializer))
    ) {
      const text = node.initializer.text;
      const objName = node.parent.parent;
      if (
        speak(text) &&
        !BRAND.has(text) &&
        !inMeta(node) &&
        !(
          ts.isCallExpression(node.parent?.parent ?? node) &&
          /^(fetch|apiFetch)$/.test(node.parent.parent.expression?.getText?.())
        )
      ) {
        if (!vals.has(text)) REG.set(text, true);
        if (WRITE && (vals.has(text) || TR[text])) {
          edits.push([
            node.initializer.getStart(),
            node.initializer.getEnd(),
            `N_(${JSON.stringify(text)})`,
          ]);
          n++;
          perFile[rel] = 1;
        }
      }
    }
    ts.forEachChild(node, v);
  };
  v(sf);
  if (!WRITE || !edits.length) continue;
  let out = src;
  for (const [s, e, r] of edits.sort((a, b) => b[0] - a[0]))
    out = out.slice(0, s) + r + out.slice(e);
  if (!/import \{[^}]*\bN_\b[^}]*\} from "@\/i18n\/marker"/.test(out)) {
    const m = [...out.matchAll(/^import[^;]*?;\n/gms)];
    const i = m.length ? m[m.length - 1].index + m[m.length - 1][0].length : 0;
    out =
      out.slice(0, i) + 'import { N_ } from "@/i18n/marker";\n' + out.slice(i);
    if (/^["']use client["']/m.test(out.slice(0, 200)) === false && i === 0) {
    }
  }
  writeFileSync(f, out);
}
const ids = [...REG.keys()];
if (!WRITE) writeFileSync(process.env.REGOUT, JSON.stringify(ids, null, 1));
else {
  const wo = JSON.parse(readFileSync("src/i18n/web-only.json", "utf8"));
  const have = new Set(Object.values(wo).map((x) => x.en));
  let k = Math.max(
    0,
    ...Object.keys(wo).map((x) => +(x.match(/^webText(\d+)$/)?.[1] ?? 0)),
  );
  for (const id of ids)
    if (TR[id] && !vals.has(id) && !have.has(id))
      wo[`webText${String(++k).padStart(4, "0")}`] = { en: id, ...TR[id] };
  writeFileSync("src/i18n/web-only.json", JSON.stringify(wo, null, 2) + "\n");
}
console.log({
  wrapped: n,
  files: Object.keys(perFile).length,
  ids: ids.length,
});
