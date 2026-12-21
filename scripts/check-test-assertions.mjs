#!/usr/bin/env node
// A test must check something our code decides (owner: "keep a test only if it would fail on a plausible
// real defect that nothing else catches").
//
// Reads every *.test.ts, *.test.tsx and *.spec.ts under src/ of the given package (web, api/uploads,
// api/realtime; Playwright specs under web/e2e run against a served page and are not read) with that package's own TypeScript parser and fails a test block that is
//   (P) presence-only: every expect is toBeInTheDocument or toBeVisible (or the negated form), or a
//       toBeDefined/toBeTruthy/toBeFalsy/toBeNull/toBeUndefined on a found element (a getBy, findBy, queryBy,
//       screen or querySelector result), and the block, with the beforeEach and beforeAll hooks around it, has no
//       click, userEvent, fireEvent, act, rerender or server.use. It proves an element is there, which JSX alone
//       decides.
//   (M) mock-call-only: every expect is toHaveBeenCalled* (or toBeCalled*). It proves a mock was reached, not
//       what our code computed.
// unless the block is listed in scripts/test-assertions-baseline.json. An entry is { file, test, reason }:
// the file path from the repo root, the full title (every describe name, then the test name, joined with
// " > ") and a one-line reason a reviewer can judge. An entry whose test is gone, or no longer matches (P) or
// (M), fails too, so the baseline cannot rot.
//
//   node scripts/check-test-assertions.mjs web                check web/ against the baseline
//   node scripts/check-test-assertions.mjs api/uploads        check api/uploads/ (the baseline is shared)
//   node scripts/check-test-assertions.mjs web --list         print every (P) and (M) block as TSV, ignoring the baseline
//
// Each package is checked on its own: an entry for another package is neither matched nor stale here.
// Exit 0 clean, 3 ran and found problems, 1 broke (read nothing, a file or the baseline could not be read).
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../", import.meta.url));
const BASELINE = "scripts/test-assertions-baseline.json";

class Broke extends Error {}

const args = process.argv.slice(2);
const list = args.includes("--list");
const packages = args.filter((a) => !a.startsWith("--"));
if (packages.length !== 1) {
  console.error(
    "usage: node scripts/check-test-assertions.mjs <package dir: web | api/uploads | api/realtime> [--list]",
  );
  process.exit(1);
}
const pkg = packages[0].replace(/\/+$/, "");
let ts;
try {
  ts = createRequire(join(root, pkg, "package.json"))("typescript");
} catch {
  console.error(
    `check-test-assertions broke: typescript is not installed under ${pkg} (run npm ci there)`,
  );
  process.exit(1);
}

const PRESENCE = new Set(["toBeInTheDocument", "toBeVisible"]);
// These say "it is there" only about a found element, so the subject has to be a query.
const FOUND = new Set([
  "toBeDefined",
  "toBeTruthy",
  "toBeFalsy",
  "toBeNull",
  "toBeUndefined",
]);
const QUERY_SUBJECT =
  /\b(get|find|query)(All)?By[A-Z]\w*\(|\bscreen\.|\bquerySelector(All)?\(|\bwithin\(/;
const MOCK_CALL =
  /^(toHaveBeenCalled|toBeCalled|toHaveBeenLastCalled|toHaveBeenNthCalled|toHaveLastBeenCalled)/;
const INTERACTION_IDENTIFIERS = new Set(["userEvent", "fireEvent", "user", "act"]);
const INTERACTION_METHODS = new Set([
  "click",
  "dblClick",
  "tripleClick",
  "rerender",
]);
const SETUP_HOOKS = new Set(["beforeEach", "beforeAll"]);

function testFiles(dir) {
  const files = [];
  for (const entry of readdirSync(join(root, dir), { withFileTypes: true })) {
    const path = `${dir}/${entry.name}`;
    if (entry.isDirectory()) {
      if (entry.name !== "node_modules") files.push(...testFiles(path));
    } else if (entry.isFile() && /\.(test|spec)\.tsx?$/.test(entry.name)) {
      files.push(path);
    }
  }
  return files.sort();
}

// `it`, `test` and `describe` (also `.only`, `.skip`, `.each(...)`) as a callee: the base name, or null.
function calleeName(call) {
  let callee = call.expression;
  if (ts.isCallExpression(callee)) callee = callee.expression;
  if (ts.isTaggedTemplateExpression(callee)) callee = callee.tag;
  while (ts.isPropertyAccessExpression(callee)) callee = callee.expression;
  return ts.isIdentifier(callee) ? callee.text : null;
}

function titleOf(sourceFile, call) {
  const first = call.arguments[0];
  if (!first) return "";
  return ts.isStringLiteralLike(first)
    ? first.text
    : first.getText(sourceFile).replace(/\s+/g, " ");
}

// What a block asserts and whether it acts on the page.
function inspect(sourceFile, ...bodies) {
  const expects = [];
  let otherAssertions = false;
  let interacts = false;
  const visit = (node) => {
    if (ts.isCallExpression(node)) {
      const callee = node.expression;
      if (ts.isPropertyAccessExpression(callee)) {
        const matcher = callee.name.text;
        let subject = callee.expression;
        while (
          ts.isPropertyAccessExpression(subject) &&
          ["not", "resolves", "rejects"].includes(subject.name.text)
        ) {
          subject = subject.expression;
        }
        if (
          ts.isCallExpression(subject) &&
          ts.isIdentifier(subject.expression) &&
          subject.expression.text === "expect"
        ) {
          expects.push({
            matcher,
            subject: subject.arguments[0]
              ? subject.arguments[0].getText(sourceFile)
              : "",
          });
        }
        if (INTERACTION_METHODS.has(matcher)) interacts = true;
        // server.use(...) replaces what the API answers for this test.
        if (
          matcher === "use" &&
          ts.isIdentifier(callee.expression) &&
          callee.expression.text === "server"
        ) {
          interacts = true;
        }
      }
      // A local helper that asserts for the block (expectX, assertX) is an assertion we cannot read here.
      if (
        ts.isIdentifier(callee) &&
        /^(expect[A-Z]|assert|verify[A-Z]|check[A-Z])/.test(callee.text)
      ) {
        otherAssertions = true;
      }
    }
    if (ts.isIdentifier(node) && INTERACTION_IDENTIFIERS.has(node.text)) {
      interacts = true;
    }
    ts.forEachChild(node, visit);
  };
  for (const body of bodies) visit(body);
  return { expects, otherAssertions, interacts };
}

const isPresence = ({ matcher, subject }) =>
  PRESENCE.has(matcher) || (FOUND.has(matcher) && QUERY_SUBJECT.test(subject));

function patternOf(sourceFile, fn, setup) {
  const { expects, otherAssertions } = inspect(sourceFile, fn.body);
  if (expects.length === 0 || otherAssertions) return null;
  if (expects.every(({ matcher }) => MOCK_CALL.test(matcher))) return "M";
  if (expects.every(isPresence)) {
    const { interacts } = inspect(sourceFile, fn.body, ...setup);
    return interacts ? null : "P";
  }
  return null;
}

function candidates(file) {
  const text = readFileSync(join(root, file), "utf8");
  const sourceFile = ts.createSourceFile(
    file,
    text,
    ts.ScriptTarget.Latest,
    true,
    file.endsWith("x") ? ts.ScriptKind.TSX : ts.ScriptKind.TS,
  );
  const found = [];
  const functionArgument = (call) =>
    call.arguments.find(
      (arg) => ts.isArrowFunction(arg) || ts.isFunctionExpression(arg),
    );

  // `setup` is the beforeEach and beforeAll bodies of the enclosing describes and of the file.
  function walk(scope, names, setup) {
    const here = [...setup];
    for (const statement of scope.statements) {
      const call = ts.isExpressionStatement(statement)
        ? statement.expression
        : null;
      if (
        call &&
        ts.isCallExpression(call) &&
        SETUP_HOOKS.has(calleeName(call) ?? "")
      ) {
        const fn = functionArgument(call);
        if (fn) here.push(fn.body);
      }
    }
    const visit = (node) => {
      if (ts.isCallExpression(node)) {
        const name = calleeName(node);
        const fn = functionArgument(node);
        if (name === "describe" && fn) {
          walk(fn.body, [...names, titleOf(sourceFile, node)], here);
          return;
        }
        if ((name === "it" || name === "test") && fn) {
          const pattern = patternOf(sourceFile, fn, here);
          if (pattern) {
            const start = sourceFile.getLineAndCharacterOfPosition(
              node.getStart(sourceFile),
            ).line;
            const end = sourceFile.getLineAndCharacterOfPosition(
              node.getEnd(),
            ).line;
            found.push({
              file,
              line: start + 1,
              lines: end - start + 1,
              test: [...names, titleOf(sourceFile, node)].join(" > "),
              pattern,
            });
          }
          return;
        }
      }
      ts.forEachChild(node, visit);
    };
    ts.forEachChild(scope, visit);
  }
  walk(sourceFile, [], []);
  return found;
}

function readBaseline() {
  if (!existsSync(join(root, BASELINE))) return [];
  let entries;
  try {
    entries = JSON.parse(readFileSync(join(root, BASELINE), "utf8"));
  } catch (error) {
    throw new Broke(`${BASELINE} is not valid JSON: ${error.message}`);
  }
  if (!Array.isArray(entries)) {
    throw new Broke(`${BASELINE} must be an array of { file, test, reason }`);
  }
  for (const [index, entry] of entries.entries()) {
    const ok =
      entry &&
      ["file", "test", "reason"].every(
        (key) => typeof entry[key] === "string" && entry[key].trim() !== "",
      );
    if (!ok) {
      throw new Broke(
        `${BASELINE} entry ${index} needs a file, a test and a reason, all non-empty strings`,
      );
    }
  }
  return entries;
}

const keyOf = (file, test) => `${file}\u0000${test}`;

function main() {
  if (!existsSync(resolve(root, pkg))) {
    throw new Broke(`${pkg} does not exist`);
  }
  const found = testFiles(
    existsSync(join(root, pkg, "src")) ? `${pkg}/src` : pkg,
  ).flatMap(candidates);

  if (list) {
    console.log("file\tline\ttest\tpattern\tlines");
    for (const c of found) {
      console.log([c.file, c.line, c.test, c.pattern, c.lines].join("\t"));
    }
    return 0;
  }

  const baseline = readBaseline();
  const listed = new Map();
  for (const entry of baseline) {
    const key = keyOf(entry.file, entry.test);
    if (listed.has(key)) {
      throw new Broke(`${BASELINE} lists ${entry.file} twice: ${entry.test}`);
    }
    listed.set(key, entry);
  }

  const problems = [];
  const matched = new Set();
  for (const c of found) {
    const key = keyOf(c.file, c.test);
    if (listed.has(key)) matched.add(key);
    else {
      const what =
        c.pattern === "P"
          ? "only asserts that something is in the document"
          : "only asserts that a mock was called";
      problems.push(`${c.file}:${c.line}  ${c.test}\n    ${what}`);
    }
  }
  const stale = [];
  for (const [key, entry] of listed) {
    if (matched.has(key) || !entry.file.startsWith(`${pkg}/`)) continue;
    stale.push(
      `${entry.file}  ${entry.test}\n    ${BASELINE} lists a test that no longer exists or is no longer presence-only or mock-call-only: remove the entry`,
    );
  }

  if (problems.length > 0) {
    console.error(
      `${problems.length} test(s) check nothing our code decides:\n\n${problems.join("\n")}\n\n` +
        "Assert behaviour our code decides (a gate, a computed value, a request built from inputs, an error branch the component owns). " +
        `If the test truly guards something nothing else catches, add it to ${BASELINE} with a reason a reviewer can judge.`,
    );
  }
  if (stale.length > 0) {
    console.error(
      `${stale.length} stale baseline entr${stale.length === 1 ? "y" : "ies"}:\n\n${stale.join("\n")}`,
    );
  }
  if (problems.length + stale.length > 0) return 3;
  console.log(
    `check-test-assertions ${pkg}: ${found.length} presence-only or mock-call-only test(s), all in ${BASELINE}.`,
  );
  return 0;
}

try {
  process.exitCode = main();
} catch (error) {
  console.error(
    `check-test-assertions broke: ${error instanceof Error ? error.message : error}`,
  );
  process.exitCode = 1;
}
