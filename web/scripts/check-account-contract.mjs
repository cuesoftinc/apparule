#!/usr/bin/env node
/**
 * check:account-contract — wired into `npm run lint`, runs without an
 * install. Every Account property docs/api/openapi.yaml lists is a field of
 * `Account` in src/models/entities/account.ts, and sign_in_method carries
 * the same values in both.
 *
 * Usage: node scripts/check-account-contract.mjs [--spec <file>] [--ts <file>]
 * Exit 0 clean, 3 findings, 1 the script broke.
 */

import { readFileSync } from "node:fs";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";

const webRoot = join(dirname(fileURLToPath(import.meta.url)), "..");
const args = process.argv.slice(2);
const flag = (name, fallback) => {
  const at = args.indexOf(name);
  return at === -1 ? fallback : resolve(args[at + 1]);
};
const specPath = flag(
  "--spec",
  join(webRoot, "..", "docs", "api", "openapi.yaml"),
);
const tsPath = flag(
  "--ts",
  join(webRoot, "src", "models", "entities", "account.ts"),
);

function specAccount(text) {
  const props = new Map();
  let inAccount = false;
  let inProps = false;
  for (const line of text.split("\n")) {
    const m = /^( +)([A-Za-z_]+):/.exec(line);
    if (!m) continue;
    if (m[1].length === 4) {
      inAccount = m[2] === "Account";
      inProps = false;
    } else if (inAccount && m[1].length === 6) {
      inProps = m[2] === "properties";
    } else if (inAccount && inProps && m[1].length === 8) {
      props.set(m[2], line);
    }
  }
  return props;
}

function tsAccount(text) {
  const start = text.indexOf("export interface Account {");
  if (start === -1) return null;
  const fields = new Map();
  let depth = 0;
  for (const line of text.slice(start).split("\n").slice(1)) {
    if (depth === 0 && line.startsWith("}")) break;
    const m = depth === 0 && /^ {2}([a-z_]+)\??:\s*(.*)$/.exec(line);
    if (m) fields.set(m[1], m[2]);
    depth += (line.match(/{/g) ?? []).length - (line.match(/}/g) ?? []).length;
  }
  return fields;
}

const values = (source) => [...source.matchAll(/[A-Za-z_]+/g)].map((v) => v[0]);
const sorted = (list) => [...list].sort().join(",");

const spec = specAccount(readFileSync(specPath, "utf8"));
const ts = tsAccount(readFileSync(tsPath, "utf8"));
if (spec.size === 0 || !ts || ts.size === 0) {
  console.error("check:account-contract: read zero Account fields");
  process.exit(1);
}

const findings = [];
for (const name of spec.keys()) {
  if (!ts.has(name)) {
    findings.push(`Account.${name} is in openapi.yaml but not in account.ts`);
  }
}
const specLine = spec.get("sign_in_method");
const tsType = ts.get("sign_in_method");
if (!specLine) findings.push("sign_in_method is missing from openapi.yaml");
if (tsType === undefined) {
  findings.push("sign_in_method is missing from account.ts");
}
if (specLine && tsType !== undefined) {
  const enumText = /enum:\s*\[([^\]]*)\]/.exec(specLine)?.[1] ?? "";
  const specValues = values(enumText);
  const tsValues = values(tsType.replace(/;$/, "")).filter(
    (v) => v !== "undefined",
  );
  if (sorted(specValues) !== sorted(tsValues)) {
    findings.push(
      `sign_in_method values differ: openapi [${sorted(specValues)}], account.ts [${sorted(tsValues)}]`,
    );
  }
}

console.log(
  `check:account-contract: ${spec.size} spec fields, ${ts.size} ts fields, ${findings.length} findings`,
);
if (findings.length > 0) {
  for (const finding of findings) console.error(`  ${finding}`);
  process.exit(3);
}
