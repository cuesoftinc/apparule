import {
  existsSync,
  readdirSync,
  readFileSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { dirname, join, relative, resolve } from "node:path";
import ts from "typescript";
const ROOT = join(process.cwd(), "src");
const WRITE = process.argv.includes("--write");
const TR = WRITE ? JSON.parse(readFileSync(process.env.TR, "utf8")) : {};
const en = JSON.parse(
  readFileSync(join(ROOT, "i18n/messages/en.json"), "utf8"),
);
const vals = new Set(Object.values(en));
const norm = (x) => x.replace(/\{\w+\}/g, "{}");
const byNorm = new Map();
for (const v of vals)
  if (/\{\w+\}/.test(v)) {
    const n = norm(v);
    byNorm.set(n, byNorm.has(n) ? null : v);
  }
const ATTRS = new Set([
  "title",
  "label",
  "placeholder",
  "aria-label",
  "alt",
  "aria-description",
  "backLabel",
  "ctaLabel",
  "line",
  "description",
  "heading",
  "hint",
  "helper",
  "emptyTitle",
  "emptyLine",
]);
const LOCKED = [
  "components/landing/",
  "app/docs/",
  "app/child-safety/",
  "app/dev/",
  "data/",
  "i18n/",
  "mocks/",
  "generated/",
  "app/api/",
];
const all = (d) =>
  readdirSync(d).flatMap((n) => {
    const p = join(d, n);
    return statSync(p).isDirectory()
      ? all(p)
      : /\.tsx?$/.test(n) && !/\.test\./.test(n)
        ? [p]
        : [];
  });
const files = all(ROOT);
// import graph -> client-reachable
const resolveSpec = (from, s) => {
  let base;
  if (s.startsWith("@/")) base = join(ROOT, s.slice(2));
  else if (s.startsWith(".")) base = resolve(dirname(from), s);
  else return null;
  for (const e of ["", ".ts", ".tsx", "/index.ts", "/index.tsx"]) {
    const p = base + e;
    if (existsSync(p) && statSync(p).isFile()) return p;
  }
  return null;
};
const srcOf = new Map(files.map((f) => [f, readFileSync(f, "utf8")]));
const isClientFile = (s) => /^["']use client["']/m.test(s.slice(0, 300));
const edges = new Map();
for (const [f, s] of srcOf) {
  const out = [];
  for (const m of s.matchAll(/(?:from|import)\s*\(?\s*["']([^"']+)["']/g)) {
    const r = resolveSpec(f, m[1]);
    if (r) out.push(r);
  }
  edges.set(f, out);
}
const clientSide = new Set(
  [...srcOf].filter(([, s]) => isClientFile(s)).map(([f]) => f),
);
const q = [...clientSide];
while (q.length) {
  const f = q.pop();
  for (const d of edges.get(f) ?? [])
    if (!clientSide.has(d)) {
      clientSide.add(d);
      q.push(d);
    }
}
const dec = (t) =>
  t
    .replace(/&apos;/g, "'")
    .replace(/&quot;/g, '"')
    .replace(/&rsquo;/g, "’")
    .replace(/&lsquo;/g, "‘")
    .replace(/&ldquo;/g, "“")
    .replace(/&rdquo;/g, "”")
    .replace(/&hellip;/g, "…")
    .replace(/&mdash;/g, "—")
    .replace(/&ndash;/g, "–")
    .replace(/&nbsp;/g, " ")
    .replace(/&middot;/g, "·")
    .replace(/&amp;/g, "&");
const speak = (x) =>
  /\p{L}{2,}/u.test(x) &&
  !/@keyframes/.test(x) &&
  !(/[-:\[\]]/.test(x) && !/[A-Z]/.test(x));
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
const camel = (x) =>
  x.replace(/[^A-Za-z0-9]+(.)?/g, (_, c) => (c ? c.toUpperCase() : ""));
const nameOf = (txt, used) => {
  const x = txt.trim();
  let n;
  if (/^(index|i|at)\s*\+\s*1$/.test(x)) n = "number";
  else if (/\.length$/.test(x)) n = "count";
  else {
    const call = x.match(/^([A-Za-z_$][\w$]*(?:\??\.[A-Za-z_$][\w$]*)*)\s*\(/);
    const base = call
      ? call[1].split(/\??\./).pop()
      : (x.match(/([A-Za-z_$][\w$]*)\s*$/) || [])[1];
    n = base
      ? camel(base.replace(/^(format|humanize)/, "")) || "value"
      : "value";
  }
  n = n.charAt(0).toLowerCase() + n.slice(1);
  let k = n,
    i = 2;
  while (used.has(k)) k = n + i++;
  used.add(k);
  return k;
};
const REG = new Map();
const stat = { done: 0, waiting: 0, noscope: 0 };
const compOf = (n) => {
  for (let p = n.parent; p; p = p.parent) {
    if (
      (ts.isFunctionDeclaration(p) ||
        ts.isArrowFunction(p) ||
        ts.isFunctionExpression(p)) &&
      p.body &&
      ts.isBlock(p.body)
    ) {
      let name = p.name?.text;
      if (!name && ts.isVariableDeclaration(p.parent))
        name = p.parent.name.getText();
      if (!name && ts.isCallExpression(p.parent)) {
        const c = p.parent.parent;
        if (c && ts.isVariableDeclaration(c)) name = c.name.getText();
      }
      if (!name && ts.isExportAssignment(p.parent)) name = "Default";
      if (name && /^[A-Z]/.test(name)) return p;
    }
  }
  return null;
};
const simpleExpr = (e) => {
  const x = e.getText();
  return !/["'`<>]/.test(x) && !/=>/.test(x) && x.length < 80;
};
let changedFiles = 0;
for (const file of files) {
  const rel = relative(ROOT, file);
  if (LOCKED.some((d) => rel.startsWith(d)) || !file.endsWith(".tsx")) continue;
  const src = srcOf.get(file);
  const sf = ts.createSourceFile(
    file,
    src,
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  const client = clientSide.has(file);
  const edits = [];
  const comps = new Set();
  const claimed = [];
  const free = (a, b) => !claimed.some(([s, e]) => a < e && b > s);
  const claim = (a, b) => claimed.push([a, b]);
  // returns msgid + call text for a plain/templated string
  const finish = (node, id, argsText, a, b, wrapper) => {
    if (!free(a, b)) return;
    const c = compOf(node);
    let msg = id;
    if (!vals.has(id)) {
      const cat = !argsText ? null : null;
    }
    const known = vals.has(id) ? id : null;
    const nm = !known && /\{\w+\}/.test(id) ? byNorm.get(norm(id)) : null;
    const use = known ?? nm ?? (TR[id] ? id : null);
    if (!known && !nm) REG.set(id, true);
    if (!use) {
      stat.waiting++;
      return;
    }
    if (!c) {
      stat.noscope++;
      return;
    }
    let call;
    if (argsText) {
      const names = [...use.matchAll(/\{(\w+)\}/g)].map((m) => m[1]);
      const exprs = argsText;
      if (names.length !== exprs.length) {
        stat.noscope++;
        return;
      } // map by position
      const map = nm ? names : exprs.map((e) => e[0]);
      call = `t(${JSON.stringify(use)}, { ${exprs.map((e, i) => `${names[i]}: ${e[1]}`).join(", ")} })`;
    } else call = `t(${JSON.stringify(use)})`;
    edits.push([a, b, wrapper ? wrapper(call) : call]);
    comps.add(c);
    claim(a, b);
    stat.done++;
  };
  const visit = (node) => {
    // mixed text + simple expressions inside one element
    if (
      (ts.isJsxElement(node) || ts.isJsxFragment(node)) &&
      node.children.length
    ) {
      const ch = [...node.children];
      const okAll = ch.every(
        (c) =>
          ts.isJsxText(c) ||
          (ts.isJsxExpression(c) &&
            c.expression &&
            simpleExpr(c.expression) &&
            !ts.isStringLiteral(c.expression)),
      );
      const hasText = ch.some(
        (c) =>
          ts.isJsxText(c) &&
          speak(dec(c.text.replace(/\s+/g, " ").trim())) &&
          !BRAND.has(dec(c.text).trim()),
      );
      const hasExpr = ch.some((c) => ts.isJsxExpression(c));
      if (okAll && hasText && hasExpr) {
        const idx = ch
          .map((c, i) => (ts.isJsxText(c) && !c.text.trim() ? -1 : i))
          .filter((i) => i >= 0);
        const a = ch[idx[0]].getStart(),
          b = ch[idx[idx.length - 1]].getEnd();
        let id = "";
        const used = new Set();
        const ex = [];
        for (const i of idx) {
          const c = ch[i];
          if (ts.isJsxText(c)) id += dec(c.text.replace(/\s+/g, " "));
          else {
            const nmx = nameOf(c.expression.getText(), used);
            id += `{${nmx}}`;
            ex.push([nmx, c.expression.getText()]);
          }
        }
        id = id.replace(/^ +| +$/g, "").replace(/ +/g, " ");
        if (speak(id.replace(/\{\w+\}/g, ""))) {
          finish(node, id, ex, a, b, (call) => `{${call}}`);
        }
      }
    }
    if (ts.isJsxText(node)) {
      const text = dec(node.text.replace(/\s+/g, " ").trim());
      if (
        speak(text) &&
        !BRAND.has(text) &&
        free(node.getStart(), node.getEnd())
      ) {
        const raw = node.text;
        const lead = raw.match(/^\s*/)[0],
          trail = raw.match(/\s*$/)[0];
        finish(
          node,
          text,
          null,
          node.getStart(),
          node.getEnd(),
          (call) => `${lead}{${call}}${trail}`,
        );
      }
    }
    if (
      ts.isJsxAttribute(node) &&
      ATTRS.has(node.name.getText()) &&
      node.initializer &&
      ts.isStringLiteral(node.initializer)
    ) {
      const text = node.initializer.text;
      if (speak(text) && !BRAND.has(text.trim()))
        finish(
          node,
          text,
          null,
          node.initializer.getStart(),
          node.initializer.getEnd(),
          (call) => `{${call}}`,
        );
    }
    if (ts.isJsxExpression(node) && node.expression) {
      const par = node.parent;
      if (
        ts.isJsxElement(par) ||
        ts.isJsxFragment(par) ||
        (ts.isJsxAttribute(par) && ATTRS.has(par.name.getText()))
      ) {
        const walk = (e) => {
          if (
            ts.isParenthesizedExpression(e) ||
            ts.isAsExpression(e) ||
            ts.isNonNullExpression(e)
          )
            return walk(e.expression);
          if (
            (ts.isStringLiteral(e) || ts.isNoSubstitutionTemplateLiteral(e)) &&
            speak(e.text) &&
            !BRAND.has(e.text.trim()) &&
            e.text === e.text.trim()
          )
            return finish(node, e.text, null, e.getStart(), e.getEnd(), null);
          if (ts.isTemplateExpression(e)) {
            const spans = e.templateSpans.map((x) => x.expression.getText());
            if (spans.some((x) => /["'`]/.test(x))) return;
            let id = e.head.text;
            const used = new Set();
            const ex = [];
            e.templateSpans.forEach((x) => {
              const nmx = nameOf(x.expression.getText(), used);
              ex.push([nmx, x.expression.getText()]);
              id += `{${nmx}}` + x.literal.text;
            });
            if (speak(id.replace(/\{\w+\}/g, "")) && id === id.trim())
              finish(node, id, ex, e.getStart(), e.getEnd(), null);
            return;
          }
          if (ts.isConditionalExpression(e)) {
            walk(e.whenTrue);
            walk(e.whenFalse);
            return;
          }
          if (ts.isBinaryExpression(e)) {
            const k = e.operatorToken.kind;
            if (
              k === ts.SyntaxKind.BarBarToken ||
              k === ts.SyntaxKind.QuestionQuestionToken
            ) {
              walk(e.left);
              walk(e.right);
            } else if (k === ts.SyntaxKind.AmpersandAmpersandToken)
              walk(e.right);
          }
        };
        walk(node.expression);
      }
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);
  if (!WRITE || !edits.length) continue;
  let out = src;
  const ins = [];
  const asyncs = [];
  for (const c of comps) {
    if (client) {
      if (!/const t = useT\(\)/.test(c.body.getText()))
        ins.push([c.body.getStart() + 1, "\n  const t = useT();"]);
    } else {
      if (!/const t = await getT\(\)/.test(c.body.getText()))
        ins.push([c.body.getStart() + 1, "\n  const t = await getT();"]);
      if (!c.modifiers?.some((m) => m.kind === ts.SyntaxKind.AsyncKeyword))
        asyncs.push(c);
    }
  }
  const ed = [...edits, ...ins.map((x) => [x[0], x[0], x[1]])];
  for (const c of asyncs) {
    if (ts.isFunctionDeclaration(c)) {
      const s = c.getStart();
      const exp = c.modifiers?.find(
        (m) =>
          m.kind === ts.SyntaxKind.ExportKeyword ||
          m.kind === ts.SyntaxKind.DefaultKeyword,
      );
      const at = c.modifiers?.length
        ? c.modifiers[c.modifiers.length - 1].getEnd()
        : s;
      ed.push([at, at, c.modifiers?.length ? " async" : "async "]);
    } else if (ts.isArrowFunction(c)) {
      const s = c.getStart();
      ed.push([s, s, "async "]);
    } else if (ts.isFunctionExpression(c)) {
      const s = c.getStart();
      ed.push([s, s, "async "]);
    }
  }
  for (const [s, e, r] of ed.sort((a, b) => b[0] - a[0] || b[1] - a[1]))
    out = out.slice(0, s) + r + out.slice(e);
  const imp = client
    ? ["useT", '"@/i18n/I18nProvider"']
    : ["getT", '"@/i18n/server"'];
  if (
    !new RegExp(
      `import \\{[^}]*\\b${imp[0]}\\b[^}]*\\} from ${imp[1].replace(/[/]/g, "\\/")}`,
    ).test(out)
  ) {
    const m = [...out.matchAll(/^import[^;]*?;\n/gms)];
    const i = m.length ? m[m.length - 1].index + m[m.length - 1][0].length : 0;
    out =
      out.slice(0, i) + `import { ${imp[0]} } from ${imp[1]};\n` + out.slice(i);
  }
  writeFileSync(file, out);
  changedFiles++;
}
const ids = [...REG.keys()];
if (!WRITE) writeFileSync(process.env.REGOUT, JSON.stringify(ids, null, 1));
else {
  const wo = JSON.parse(readFileSync("src/i18n/web-only.json", "utf8"));
  const have = new Set(Object.values(wo).map((x) => x.en));
  let n = Math.max(
    0,
    ...Object.keys(wo).map((k) => +(k.match(/^webText(\d+)$/)?.[1] ?? 0)),
  );
  const ph = (x) =>
    [...x.matchAll(/\{(\w+)\}/g)]
      .map((m) => m[1])
      .sort()
      .join(",");
  for (const id of ids) {
    if (!TR[id] || vals.has(id) || have.has(id)) continue;
    for (const l of ["fr", "pt", "sw", "ar"])
      if (ph(TR[id][l]) !== ph(id))
        throw new Error(`placeholders differ: ${id} / ${l}`);
    wo[`webText${String(++n).padStart(4, "0")}`] = { en: id, ...TR[id] };
  }
  writeFileSync("src/i18n/web-only.json", JSON.stringify(wo, null, 2) + "\n");
}
console.log({ ...stat, ids: ids.length, changedFiles });
