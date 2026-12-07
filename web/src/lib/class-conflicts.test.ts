// @vitest-environment node
import { readFileSync, readdirSync } from "node:fs";
import { join, relative, resolve, dirname } from "node:path";
import ts from "typescript";
import { describe, expect, it } from "vitest";
import { classConflicts, colourUtility } from "./class-conflicts";

/**
 * One text colour and one background colour per element. Two utilities of one
 * kind under the same variants leave the winner to the stylesheet order, which
 * is how a selected chip lost its white label to a type role's dark one. The
 * scan reads every className in src (resolving constants, imports, clsx calls,
 * conditionals and the className a component takes) and fails on any element
 * that can end up with two.
 */

const SRC = join(process.cwd(), "src");

interface Source {
  file: string;
  sf: ts.SourceFile;
  decls: Map<string, ts.Expression[]>;
  funcs: Map<string, ts.FunctionDeclaration>;
  /** Parameter values while the body of a called function is read. */
  bound?: Map<string, string[]>;
  imports: Map<string, { file: string; name: string }>;
}

type Reader = {
  read: (file: string) => string | null;
};

const CAP = 200;
const PASSED = "§className§";
const JOINERS = new Set(["clsx", "cn", "cx", "classNames", "twJoin"]);

const product = (a: string[], b: string[]): string[] => {
  const out = new Set<string>();
  for (const x of a)
    for (const y of b) {
      out.add(`${x} ${y}`.trim());
      if (out.size > CAP) return [...out];
    }
  return [...out];
};
const union = (a: string[], b: string[]): string[] =>
  [...new Set([...a, ...b])].slice(0, CAP);

function unwrap(node: ts.Node): ts.Node {
  let n = node;
  while (
    ts.isParenthesizedExpression(n) ||
    ts.isAsExpression(n) ||
    ts.isNonNullExpression(n) ||
    ts.isSatisfiesExpression(n)
  ) {
    n = n.expression;
  }
  return n;
}

const keyOf = (name: ts.PropertyName | undefined): string | null =>
  name && (ts.isIdentifier(name) || ts.isStringLiteral(name))
    ? name.text
    : null;

export function createScanner(reader: Reader) {
  const cache = new Map<string, Source | null>();

  function resolveImport(from: string, spec: string): string | null {
    let target: string;
    if (spec.startsWith("@/")) target = join(SRC, spec.slice(2));
    else if (spec.startsWith(".")) target = resolve(dirname(from), spec);
    else return null;
    for (const candidate of [
      `${target}.ts`,
      `${target}.tsx`,
      `${target}/index.ts`,
      `${target}/index.tsx`,
      target,
    ]) {
      if (reader.read(candidate) !== null) return candidate;
    }
    return null;
  }

  function load(file: string): Source | null {
    if (cache.has(file)) return cache.get(file) ?? null;
    const text = reader.read(file);
    if (text === null) {
      cache.set(file, null);
      return null;
    }
    const sf = ts.createSourceFile(
      file,
      text,
      ts.ScriptTarget.Latest,
      true,
      file.endsWith("x") ? ts.ScriptKind.TSX : ts.ScriptKind.TS,
    );
    const source: Source = {
      file,
      sf,
      decls: new Map(),
      funcs: new Map(),
      imports: new Map(),
    };
    cache.set(file, source);
    const walk = (n: ts.Node) => {
      if (ts.isFunctionDeclaration(n) && n.name && n.body) {
        source.funcs.set(n.name.text, n);
      }
      if (
        ts.isVariableDeclaration(n) &&
        ts.isIdentifier(n.name) &&
        n.initializer
      ) {
        const list = source.decls.get(n.name.text) ?? [];
        list.push(n.initializer);
        source.decls.set(n.name.text, list);
      }
      if (
        ts.isImportDeclaration(n) &&
        n.importClause &&
        ts.isStringLiteral(n.moduleSpecifier)
      ) {
        const target = resolveImport(file, n.moduleSpecifier.text);
        if (target) {
          const bindings = n.importClause.namedBindings;
          if (bindings && ts.isNamedImports(bindings)) {
            for (const el of bindings.elements) {
              source.imports.set(el.name.text, {
                file: target,
                name: (el.propertyName ?? el.name).text,
              });
            }
          }
          if (n.importClause.name) {
            source.imports.set(n.importClause.name.text, {
              file: target,
              name: "default",
            });
          }
        }
      }
      ts.forEachChild(n, walk);
    };
    walk(sf);
    return source;
  }

  function findDecls(name: string, env: Source) {
    const out: { node: ts.Expression; env: Source }[] = [];
    const local = env.decls.get(name);
    if (local) {
      for (const node of local) out.push({ node, env });
      return out;
    }
    const imported = env.imports.get(name);
    const other = imported ? load(imported.file) : null;
    const remote = other?.decls.get(imported?.name ?? "");
    if (other && remote)
      for (const node of remote) out.push({ node, env: other });
    return out;
  }

  function objects(
    node: ts.Expression,
    env: Source,
  ): { node: ts.Node; env: Source }[] {
    if (ts.isIdentifier(node)) {
      return findDecls(node.text, env).map((d) => ({
        node: unwrap(d.node),
        env: d.env,
      }));
    }
    if (
      ts.isPropertyAccessExpression(node) ||
      ts.isElementAccessExpression(node)
    ) {
      const key = ts.isPropertyAccessExpression(node)
        ? node.name.text
        : node.argumentExpression && ts.isStringLiteral(node.argumentExpression)
          ? node.argumentExpression.text
          : null;
      const out: { node: ts.Node; env: Source }[] = [];
      for (const parent of objects(node.expression, env)) {
        if (!ts.isObjectLiteralExpression(parent.node)) continue;
        for (const p of parent.node.properties) {
          if (
            ts.isPropertyAssignment(p) &&
            (key === null || keyOf(p.name) === key)
          ) {
            out.push({ node: unwrap(p.initializer), env: parent.env });
          }
        }
      }
      return out;
    }
    return [];
  }

  type Cond =
    | { kind: "eq"; key: string; lit: string }
    | { kind: "bool"; key: string; neg: boolean };

  function condition(node: ts.Expression): Cond | null {
    const c = unwrap(node) as ts.Expression;
    if (
      ts.isBinaryExpression(c) &&
      c.operatorToken.kind === ts.SyntaxKind.EqualsEqualsEqualsToken &&
      (ts.isStringLiteral(c.right) ||
        ts.isNumericLiteral(c.right) ||
        ts.isNoSubstitutionTemplateLiteral(c.right))
    ) {
      return { kind: "eq", key: c.left.getText(), lit: c.right.text };
    }
    if (
      ts.isBinaryExpression(c) &&
      c.operatorToken.kind === ts.SyntaxKind.BarBarToken
    ) {
      const l = condition(c.left);
      const r = condition(c.right);
      if (l?.kind === "eq" && r?.kind === "eq" && l.key === r.key) {
        return { kind: "eq", key: l.key, lit: `${l.lit}|${r.lit}` };
      }
    }
    if (
      ts.isPrefixUnaryExpression(c) &&
      c.operator === ts.SyntaxKind.ExclamationToken &&
      (ts.isIdentifier(c.operand) || ts.isPropertyAccessExpression(c.operand))
    ) {
      return { kind: "bool", key: c.operand.getText(), neg: true };
    }
    if (ts.isIdentifier(c) || ts.isPropertyAccessExpression(c)) {
      return { kind: "bool", key: c.getText(), neg: false };
    }
    return null;
  }

  // clsx arguments `a === "x" && "..."` that test one value for different
  // literals (or `flag` against `!flag`) never apply together.
  function joinArgs(
    args: readonly ts.Expression[],
    env: Source,
    depth: number,
  ) {
    let acc = [""];
    const groups = new Map<
      string,
      { kind: Cond["kind"]; members: { cond: Cond; alts: string[] }[] }
    >();
    for (const arg of args) {
      if (
        ts.isBinaryExpression(arg) &&
        arg.operatorToken.kind === ts.SyntaxKind.AmpersandAmpersandToken
      ) {
        const cond = condition(arg.left);
        if (cond) {
          const id = cond.kind + cond.key;
          const group = groups.get(id) ?? { kind: cond.kind, members: [] };
          group.members.push({
            cond,
            alts: evaluate(arg.right, env, depth + 1),
          });
          groups.set(id, group);
          continue;
        }
      }
      acc = product(
        acc,
        ts.isObjectLiteralExpression(arg)
          ? objectKeys(arg)
          : evaluate(arg, env, depth + 1),
      );
    }
    for (const group of groups.values()) {
      const by = new Map<string, string[]>();
      for (const { cond, alts } of group.members) {
        const k =
          cond.kind === "eq" ? cond.lit : cond.neg ? "negative" : "positive";
        by.set(k, product(by.get(k) ?? [""], alts));
      }
      let alts = [""];
      for (const v of by.values()) alts = union(alts, v);
      if (group.kind === "bool" && by.has("positive") && by.has("negative")) {
        alts = [...(by.get("positive") ?? []), ...(by.get("negative") ?? [])];
      }
      acc = product(acc, alts);
    }
    return acc;
  }

  function objectKeys(node: ts.ObjectLiteralExpression): string[] {
    let acc = [""];
    for (const p of node.properties) {
      if (ts.isPropertyAssignment(p) && p.name && ts.isStringLiteral(p.name)) {
        acc = product(acc, union([""], [p.name.text]));
      }
    }
    return acc;
  }

  /** Every class string [node] can produce, one entry per way its conditions can fall. */
  function evaluate(
    node: ts.Node | undefined,
    env: Source,
    depth = 0,
  ): string[] {
    if (!node || depth > 12) return [""];
    if (ts.isStringLiteral(node) || ts.isNoSubstitutionTemplateLiteral(node)) {
      return [node.text];
    }
    if (
      ts.isParenthesizedExpression(node) ||
      ts.isAsExpression(node) ||
      ts.isNonNullExpression(node) ||
      ts.isSatisfiesExpression(node)
    ) {
      return evaluate(node.expression, env, depth + 1);
    }
    if (ts.isTemplateExpression(node)) {
      let acc = [node.head.text];
      for (const span of node.templateSpans) {
        acc = product(acc, evaluate(span.expression, env, depth + 1));
        acc = product(acc, [span.literal.text]);
      }
      return acc;
    }
    if (ts.isIdentifier(node)) {
      const bound = env.bound?.get(node.text);
      if (bound) return bound;
      const decls = findDecls(node.text, env);
      if (!decls.length) return node.text === "className" ? [PASSED] : [""];
      let out: string[] = [];
      for (const d of decls)
        out = union(out, evaluate(d.node, d.env, depth + 1));
      return out;
    }
    if (ts.isConditionalExpression(node)) {
      return union(
        evaluate(node.whenTrue, env, depth + 1),
        evaluate(node.whenFalse, env, depth + 1),
      );
    }
    if (ts.isBinaryExpression(node)) {
      const k = node.operatorToken.kind;
      if (k === ts.SyntaxKind.AmpersandAmpersandToken) {
        return union([""], evaluate(node.right, env, depth + 1));
      }
      if (
        k === ts.SyntaxKind.BarBarToken ||
        k === ts.SyntaxKind.QuestionQuestionToken
      ) {
        return union(
          evaluate(node.left, env, depth + 1),
          evaluate(node.right, env, depth + 1),
        );
      }
      if (k === ts.SyntaxKind.PlusToken) {
        return product(
          evaluate(node.left, env, depth + 1),
          evaluate(node.right, env, depth + 1),
        );
      }
      return [""];
    }
    if (
      ts.isPropertyAccessExpression(node) ||
      ts.isElementAccessExpression(node)
    ) {
      const key = ts.isPropertyAccessExpression(node)
        ? node.name.text
        : node.argumentExpression &&
            (ts.isStringLiteral(node.argumentExpression) ||
              ts.isNumericLiteral(node.argumentExpression))
          ? node.argumentExpression.text
          : null;
      // A parameter bound to literal arguments picks those entries only.
      const argument =
        key === null && ts.isElementAccessExpression(node)
          ? node.argumentExpression
          : null;
      const picked =
        argument && ts.isIdentifier(argument)
          ? env.bound?.get(argument.text)
          : undefined;
      const wanted = (name: string | null) =>
        key === null
          ? !picked ||
            picked.every((v) => v === "") ||
            picked.includes(name ?? "")
          : name === key;
      let out: string[] | null = null;
      for (const obj of objects(node.expression, env)) {
        if (!ts.isObjectLiteralExpression(obj.node)) continue;
        for (const p of obj.node.properties) {
          if (ts.isPropertyAssignment(p) && wanted(keyOf(p.name))) {
            out = union(out ?? [], evaluate(p.initializer, obj.env, depth + 1));
          }
        }
      }
      return out ?? [""];
    }
    if (ts.isArrayLiteralExpression(node)) {
      let acc = [""];
      for (const el of node.elements) {
        acc = product(
          acc,
          evaluate(ts.isSpreadElement(el) ? el.expression : el, env, depth + 1),
        );
      }
      return acc;
    }
    if (ts.isCallExpression(node)) {
      const callee = node.expression;
      if (ts.isIdentifier(callee) && JOINERS.has(callee.text)) {
        return joinArgs(node.arguments, env, depth);
      }
      if (
        ts.isPropertyAccessExpression(callee) &&
        callee.name.text === "join"
      ) {
        return evaluate(callee.expression, env, depth + 1);
      }
      if (ts.isIdentifier(callee))
        return callResult(callee.text, node, env, depth);
    }
    return [""];
  }

  /** What a call to a function of src returns, read from its return statements with its parameters bound to the arguments. */
  function callResult(
    name: string,
    call: ts.CallExpression,
    env: Source,
    depth: number,
  ): string[] {
    let home: Source | null = env;
    let fn: ts.Node | undefined = env.funcs.get(name);
    if (!fn) {
      const local = env.decls.get(name)?.[0];
      if (
        local &&
        (ts.isArrowFunction(local) || ts.isFunctionExpression(local))
      ) {
        fn = local;
      } else {
        const imported = env.imports.get(name);
        home = imported ? load(imported.file) : null;
        fn = home?.funcs.get(imported?.name ?? "");
        const remote = home?.decls.get(imported?.name ?? "")?.[0];
        if (
          !fn &&
          remote &&
          (ts.isArrowFunction(remote) || ts.isFunctionExpression(remote))
        ) {
          fn = remote;
        }
      }
    }
    if (!home || !fn || !ts.isFunctionLike(fn) || !("body" in fn) || !fn.body) {
      return [""];
    }
    const bound = new Map<string, string[]>();
    fn.parameters.forEach((p, i) => {
      if (ts.isIdentifier(p.name)) {
        bound.set(
          p.name.text,
          call.arguments[i]
            ? evaluate(call.arguments[i], env, depth + 1)
            : [""],
        );
      }
    });
    const inner: Source = { ...home, bound };
    const body = fn.body;
    if (!ts.isBlock(body)) return evaluate(body, inner, depth + 1);
    let out: string[] = [];
    for (const st of body.statements) {
      if (ts.isReturnStatement(st) && st.expression) {
        out = union(out, evaluate(st.expression, inner, depth + 1));
      }
    }
    return out.length ? out : [""];
  }

  const colourTokens = (classes: string) =>
    classes
      .split(/\s+/)
      .map((t) => colourUtility(t))
      .filter((u): u is NonNullable<typeof u> => u !== null);

  /** Every element, clsx call and class literal in [files] that can set a colour twice. */
  function scan(files: string[]) {
    const found = new Map<string, Set<string>>();
    const report = (
      file: string,
      line: number,
      kind: string,
      lines: string[],
    ) => {
      const id = `${relative(SRC, file)}:${line}${kind.startsWith("<") ? ` [${kind}]` : ""}`;
      const set = found.get(id) ?? new Set<string>();
      for (const l of lines) set.add(l);
      found.set(id, set);
    };
    const sources = files
      .map((f) => load(f))
      .filter((s): s is Source => s !== null);
    const lineOf = (s: Source, n: ts.Node) =>
      s.sf.getLineAndCharacterOfPosition(n.getStart()).line + 1;

    // The colours each component sets on the className it forwards.
    const owned = new Map<string, Set<string>>();
    // A component that hands its className on to another component.
    const forwards = new Map<string, string[]>();
    const ownedBy = (key: string, seen = new Set<string>()): string[] => {
      if (seen.has(key)) return [];
      seen.add(key);
      return [
        ...(owned.get(key) ?? []),
        ...(forwards.get(key) ?? []).flatMap((to) => ownedBy(to, seen)),
      ];
    };
    const componentOf = (n: ts.Node) => {
      for (let p = n.parent; p; p = p.parent) {
        if (
          (ts.isFunctionDeclaration(p) || ts.isVariableDeclaration(p)) &&
          p.name &&
          ts.isIdentifier(p.name) &&
          /^[A-Z]/.test(p.name.text)
        ) {
          return p.name.text;
        }
      }
      return null;
    };
    const classNameExpr = (n: ts.Node) =>
      ts.isJsxAttribute(n) &&
      ts.isIdentifier(n.name) &&
      n.name.text === "className" &&
      n.initializer
        ? ts.isJsxExpression(n.initializer)
          ? n.initializer.expression
          : n.initializer
        : null;

    for (const s of sources) {
      const visit = (n: ts.Node) => {
        let expr: ts.Node | null | undefined = null;
        let kind = "";
        const attr = classNameExpr(n);
        if (attr) {
          expr = attr;
          kind = "className";
        } else if (
          ts.isCallExpression(n) &&
          ts.isIdentifier(n.expression) &&
          JOINERS.has(n.expression.text)
        ) {
          expr = n;
          kind = "clsx";
        } else if (
          ts.isStringLiteral(n) ||
          ts.isNoSubstitutionTemplateLiteral(n)
        ) {
          expr = n;
          kind = "literal";
        }
        if (expr) {
          const alts = evaluate(expr, s);
          for (const alt of alts) {
            const lines = classConflicts(alt);
            if (lines.length) report(s.file, lineOf(s, n), kind, lines);
          }
          if (attr && alts.some((a) => a.includes(PASSED))) {
            const name = componentOf(n);
            if (name) {
              const key = `${s.file}#${name}`;
              const tag = n.parent.parent;
              if (
                (ts.isJsxOpeningElement(tag) ||
                  ts.isJsxSelfClosingElement(tag)) &&
                ts.isIdentifier(tag.tagName) &&
                /^[A-Z]/.test(tag.tagName.text)
              ) {
                const imported = s.imports.get(tag.tagName.text);
                const edges = forwards.get(key) ?? [];
                edges.push(
                  imported
                    ? `${imported.file}#${imported.name}`
                    : `${s.file}#${tag.tagName.text}`,
                );
                forwards.set(key, edges);
              }
              const set = owned.get(key) ?? new Set<string>();
              for (const a of alts) {
                for (const u of colourTokens(a)) {
                  set.add(`${u.kind}|${u.variants}|${u.token}`);
                }
              }
              owned.set(key, set);
            }
          }
        }
        ts.forEachChild(n, visit);
      };
      visit(s.sf);
    }

    // A className handed to a component that already sets the same colour.
    for (const s of sources) {
      const visit = (n: ts.Node) => {
        if (
          (ts.isJsxOpeningElement(n) || ts.isJsxSelfClosingElement(n)) &&
          ts.isIdentifier(n.tagName) &&
          /^[A-Z]/.test(n.tagName.text)
        ) {
          const name = n.tagName.text;
          const prop = n.attributes.properties.find(
            (p) =>
              ts.isJsxAttribute(p) &&
              ts.isIdentifier(p.name) &&
              p.name.text === "className",
          );
          const expr = prop ? classNameExpr(prop) : null;
          if (expr) {
            const imported = s.imports.get(name);
            const keys = [
              imported
                ? `${imported.file}#${imported.name}`
                : `${s.file}#${name}`,
            ];
            for (const key of keys) {
              for (const alt of evaluate(expr, s)) {
                for (const u of colourTokens(alt)) {
                  for (const own of ownedBy(key)) {
                    const [kind, variants, token] = own.split("|");
                    if (
                      kind === u.kind &&
                      variants === u.variants &&
                      token !== u.token
                    ) {
                      report(s.file, lineOf(s, n), `<${name}>`, [
                        `${kind}: ${u.token} (passed) + ${token} (in ${relative(SRC, key.split("#")[0])})`,
                      ]);
                    }
                  }
                }
              }
            }
          }
        }
        ts.forEachChild(n, visit);
      };
      visit(s.sf);
    }

    return [...found.entries()]
      .sort(([a], [b]) => a.localeCompare(b))
      .map(([id, lines]) => `${id} ${[...lines].join(" | ")}`);
  }

  return { scan };
}

function sourceFiles(dir: string): string[] {
  return readdirSync(dir, { withFileTypes: true }).flatMap((entry) => {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      return entry.name === "legacy" ? [] : sourceFiles(path);
    }
    return /\.tsx?$/.test(entry.name) &&
      !/\.test\.tsx?$|\.d\.ts$/.test(entry.name)
      ? [path]
      : [];
  });
}

function scanVirtual(files: Record<string, string>) {
  const abs = Object.fromEntries(
    Object.entries(files).map(([k, v]) => [join(SRC, k), v]),
  );
  return createScanner({ read: (f) => abs[f] ?? null }).scan(Object.keys(abs));
}

describe("colour utilities", () => {
  it("tells a colour from a size, alignment, gradient or image", () => {
    expect(colourUtility("text-ln-text")?.kind).toBe("text");
    expect(colourUtility("hover:text-[#fff]")?.kind).toBe("text");
    expect(colourUtility("bg-ln-accent/10")?.kind).toBe("bg");
    for (const token of [
      "text-body",
      "text-[12px]",
      "text-center",
      "text-shadow-sm",
      "bg-linear-to-r",
      "bg-cover",
      "bg-[url(/x.png)]",
      "flex",
    ]) {
      expect(colourUtility(token), token).toBeNull();
    }
  });

  it("flags two colours of one kind under the same variants only", () => {
    expect(classConflicts("text-ln-text text-ln-on-accent")).toEqual([
      "text: text-ln-text + text-ln-on-accent",
    ]);
    expect(classConflicts("bg-a bg-b/10")).toEqual(["bg: bg-a + bg-b/10"]);
    expect(
      classConflicts("hover:bg-a dark:hover:bg-b hover:dark:bg-c"),
    ).toEqual(["bg: dark:hover:bg-b + hover:dark:bg-c"]);
    expect(
      classConflicts(
        "text-ln-text hover:text-ln-accent dark:text-ln-text-2 bg-a hover:bg-b text-[12px] text-center",
      ),
    ).toEqual([]);
    expect(classConflicts("text-a text-a")).toEqual([]);
  });
});

describe("class scan", () => {
  it("finds a role constant that carries a colour beside another colour", () => {
    const found = scanVirtual({
      "role.ts": 'export const TYPE = { label: "text-[12px] text-ln-text" };',
      "chip.tsx": `
        import clsx from "clsx";
        import { TYPE } from "./role";
        const ON = "bg-a text-ln-on-accent";
        export const Chip = () => <b className={clsx(TYPE.label, ON)} />;
      `,
    });
    expect(found).toHaveLength(1);
    expect(found.join("\n")).toContain(
      "text: text-ln-text + text-ln-on-accent",
    );
  });

  it("finds a colour passed to a component that sets its own", () => {
    const found = scanVirtual({
      "pill.tsx": `
        import clsx from "clsx";
        export function Pill({ className }: { className?: string }) {
          return <span className={clsx("bg-media-pill", className)} />;
        }
      `,
      "use.tsx": `
        import { Pill } from "./pill";
        export const Use = () => <Pill className="bg-transparent" />;
      `,
    });
    expect(found.join("\n")).toContain(
      "bg: bg-transparent (passed) + bg-media-pill",
    );
  });

  it("reads the class string a helper function returns", () => {
    const found = scanVirtual({
      "type.ts": `
        import clsx from "clsx";
        export function ty(ink?: string) {
          return clsx("text-[12px]", ink ?? "text-ln-text");
        }
      `,
      "chip.tsx": `
        import { ty } from "./type";
        export const Chip = () => <b className={ty() + " text-ln-on-accent"} />;
      `,
      "ok.tsx": `
        import { ty } from "./type";
        export const Ok = () => <b className={ty("text-ln-on-accent")} />;
      `,
    });
    expect(found.join("\n")).toContain("chip.tsx");
    expect(found.join("\n")).not.toContain("ok.tsx");
  });

  it("follows a className a component forwards to another component", () => {
    const found = scanVirtual({
      "glyph.tsx": `
        import clsx from "clsx";
        export function Glyph({ className }: { className?: string }) {
          return <svg className={clsx("text-ln-text", className)} />;
        }
      `,
      "icon.tsx": `
        import { Glyph } from "./glyph";
        export function Icon({ className }: { className?: string }) {
          return <Glyph className={className} />;
        }
      `,
      "use.tsx": `
        import { Icon } from "./icon";
        export const Use = () => <Icon className="text-ln-accent" />;
      `,
    });
    expect(found.join("\n")).toContain(
      "text: text-ln-accent (passed) + text-ln-text",
    );
  });

  it("finds two colours in conditional branches that can both apply", () => {
    const found = scanVirtual({
      "a.tsx": `
        import clsx from "clsx";
        export const A = ({ on, off }: { on: boolean; off: boolean }) => (
          <i className={clsx("text-a", on && "text-b", off && "bg-x", "bg-y")} />
        );
      `,
    });
    expect(found.join("\n")).toContain("text: text-a + text-b");
    expect(found.join("\n")).toContain("bg: bg-y + bg-x");
  });

  it("passes branches that exclude each other", () => {
    expect(
      scanVirtual({
        "a.tsx": `
          import clsx from "clsx";
          export const A = ({ tone, on }: { tone: string; on: boolean }) => (
            <i
              className={clsx(
                tone === "a" && "text-a",
                tone === "b" && "text-b",
                on ? "bg-x" : "bg-y",
                on && "border-p",
                !on && "border-q",
                on && "hover:text-p",
                !on && "hover:text-q",
              )}
            />
          );
        `,
      }),
    ).toEqual([]);
  });

  it("no element in src can end up with two text colours or two backgrounds", () => {
    const files = sourceFiles(SRC);
    expect(files.length).toBeGreaterThan(300);
    const found = createScanner({
      read: (f) => {
        try {
          return readFileSync(f, "utf8");
        } catch {
          return null;
        }
      },
    }).scan(files);
    expect(found).toEqual([]);
  }, 60_000);
});
