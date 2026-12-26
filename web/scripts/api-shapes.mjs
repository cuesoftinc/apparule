// The API's response shapes as docs/api/openapi.yaml writes them, and the two
// comparisons check:api-shapes makes with them: a web reader type against a
// schema, and a mock answer against the schema of its route. Shared by
// scripts/check-api-shapes.mjs (readers, in `npm run lint`) and
// src/mocks/api-shapes.test.ts (mock answers, in `npm run test`).

import { readdirSync, readFileSync } from "node:fs";
import { basename, join } from "node:path";
import { parse } from "yaml";

export function loadSpec(path) {
  return parse(readFileSync(path, "utf8"));
}

/** Follows a local $ref ("#/components/schemas/X") to its schema. */
export function deref(spec, schema) {
  let s = schema;
  for (let hops = 0; s && s.$ref && hops < 20; hops += 1) {
    const path = s.$ref.replace(/^#\//, "").split("/");
    s = path.reduce((node, key) => node?.[key], spec);
  }
  return s ?? {};
}

const kindOfValue = (v) =>
  v === null
    ? "null"
    : Array.isArray(v)
      ? "array"
      : typeof v === "number"
        ? "number"
        : typeof v;

/** The JSON kinds a schema allows (string, number, boolean, object, array, null); empty when it does not say. */
export function schemaKinds(spec, schema) {
  const s = deref(spec, schema);
  const out = new Set();
  const types = Array.isArray(s.type) ? s.type : s.type ? [s.type] : [];
  for (const t of types) out.add(t === "integer" ? "number" : t);
  if (s.enum) for (const v of s.enum) out.add(kindOfValue(v));
  if ("const" in s) out.add(kindOfValue(s.const));
  if (s.properties && types.length === 0) out.add("object");
  if (s.items && types.length === 0) out.add("array");
  for (const branch of [...(s.oneOf ?? []), ...(s.anyOf ?? [])]) {
    for (const k of schemaKinds(spec, branch)) out.add(k);
  }
  for (const branch of s.allOf ?? []) {
    for (const k of schemaKinds(spec, branch)) out.add(k);
  }
  return out;
}

/** The object properties a schema declares, allOf and oneOf branches merged. */
export function schemaProps(spec, schema) {
  const s = deref(spec, schema);
  const props = { ...(s.properties ?? {}) };
  const required = new Set(s.required ?? []);
  for (const branch of [
    ...(s.allOf ?? []),
    ...(s.oneOf ?? []),
    ...(s.anyOf ?? []),
  ]) {
    const inner = schemaProps(spec, branch);
    Object.assign(props, inner.props);
    if (s.allOf?.includes(branch)) {
      for (const r of inner.required) required.add(r);
    }
  }
  return { props, required };
}

/** True when a schema leaves its keys open (a map, or an object with no properties named). */
export function openObject(spec, schema) {
  const s = deref(spec, schema);
  if (s.additionalProperties && s.additionalProperties !== false) return true;
  const { props } = schemaProps(spec, s);
  return Object.keys(props).length === 0;
}

/** The Go packages whose structs are the API's answers (api/common/internal/<pkg>), model first. */
export const GO_PACKAGES = ["model", "ads", "shipping"];

/** Schemas whose Go struct has another name. */
export const GO_NAMES = {
  MeasurementSession: "Session",
  ModerationQueueItem: "Report",
  Message: "ChatMessage",
};

const refName = (schema) =>
  schema?.$ref?.startsWith("#/components/schemas/")
    ? schema.$ref.slice("#/components/schemas/".length)
    : null;

/**
 * Checks a JSON value against a schema the way the API means it: every
 * required key is present, no key the API does not send (the schema's, or the
 * Go struct's of the same name: `go` from loadGoStructs), and each value of an
 * allowed kind. Pushes one line per difference onto `findings`.
 */
export function validate(spec, schema, value, where, findings, opts = {}) {
  const { go = new Map(), depth = 0 } = opts;
  if (depth > 12) return;
  const named = refName(schema);
  const goName =
    opts.goName ??
    schema?.["x-go"] ??
    (go.has(GO_NAMES[named] ?? named) ? (GO_NAMES[named] ?? named) : null);
  // The type-qualified paths of this value (Report.subject_preview), from the
  // nearest named schema or Go struct: one per name it goes by.
  const names = [named, goName].filter(Boolean);
  const typed = names.length > 0 ? [...new Set(names)] : (opts.typed ?? []);
  const s = deref(spec, schema);
  const kinds = schemaKinds(spec, s);
  const kind = kindOfValue(value);
  if (kinds.size > 0 && !kinds.has(kind)) {
    findings.push(
      `${where}: is ${kind}, the API sends ${[...kinds].join("|")}`,
    );
    return;
  }
  if (s.enum && !s.enum.some((v) => v === value)) {
    findings.push(
      `${where}: ${JSON.stringify(value)} is not one of ${JSON.stringify(s.enum)}`,
    );
  }
  const next = () => ({ go, depth: depth + 1, typed });
  if (kind === "array") {
    const items =
      s.items ?? s.oneOf?.map((b) => deref(spec, b).items).find(Boolean);
    if (items) {
      value.forEach((item, i) =>
        validate(spec, items, item, `${where}[${i}]`, findings, {
          ...next(),
          goName: opts.goName,
        }),
      );
    }
    return;
  }
  if (kind !== "object") return;
  const branches = [...(s.oneOf ?? []), ...(s.anyOf ?? [])];
  if (branches.length > 0 && !s.properties) {
    // The value must match one branch; report the closest when none does.
    let best = null;
    for (const branch of branches) {
      if (!schemaKinds(spec, branch).has("object")) continue;
      const out = [];
      validate(spec, branch, value, where, out, next());
      if (out.length === 0) return;
      if (!best || out.length < best.length) best = out;
    }
    if (best) findings.push(...best);
    return;
  }
  if (s.additionalProperties && s.additionalProperties !== false) {
    if (typeof s.additionalProperties === "object") {
      for (const [k, v] of Object.entries(value)) {
        validate(
          spec,
          s.additionalProperties,
          v,
          `${where}.${k}`,
          findings,
          next(),
        );
      }
    }
    return;
  }
  const { props, required } = schemaProps(spec, s);
  const goFields = goName ? go.get(goName) : undefined;
  if (Object.keys(props).length === 0 && !goFields) return;
  // Always sent: what the schema requires, and every Go field without omitempty.
  const always = new Set(required);
  for (const [key, f] of goFields ?? []) if (!f.omit) always.add(key);
  for (const key of always) {
    if (!(key in value))
      findings.push(`${where}.${key}: the API always sends it, missing`);
  }
  for (const [key, v] of Object.entries(value)) {
    const goField = goFields?.get(key);
    if (!(key in props) && goField === undefined) {
      const as = typed.map((t) => `${t}.${key}`).join(" | ");
      findings.push(
        `${where}.${key}: the API does not send it${as ? ` [${as}]` : ""}`,
      );
      continue;
    }
    if (v === undefined) continue;
    // A Go pointer is null on the wire when unset, whatever the document says.
    if (v === null && goField?.type.startsWith("*")) continue;
    const nested = goTypeRef(goField);
    validate(spec, props[key] ?? {}, v, `${where}.${key}`, findings, {
      go,
      depth: depth + 1,
      goName: nested && go.has(nested.name) ? nested.name : undefined,
      typed: typed.map((t) => `${t}.${key}`),
    });
  }
}

/** The schema of a route's success answer, or null when it documents no JSON body. */
export function responseSchema(spec, method, path) {
  const op = spec.paths?.[path]?.[method.toLowerCase()];
  if (!op) return null;
  for (const status of ["200", "201", "202"]) {
    const res = deref(spec, op.responses?.[status]);
    const schema = res?.content?.["application/json"]?.schema;
    if (schema) return schema;
  }
  return null;
}

/** The documented path template a concrete path matches ("/api/v1/stories/x" -> "/api/v1/stories/{id}"). */
export function matchPath(spec, path) {
  if (spec.paths?.[path]) return path;
  const parts = path.split("/");
  let best = null;
  for (const template of Object.keys(spec.paths ?? {})) {
    const tparts = template.split("/");
    if (tparts.length !== parts.length) continue;
    let literal = 0;
    const ok = tparts.every((t, i) => {
      if (/^\{.+\}$/.test(t)) return true;
      if (t === parts[i]) {
        literal += 1;
        return true;
      }
      return false;
    });
    if (ok && (!best || literal > best.literal)) best = { template, literal };
  }
  return best?.template ?? null;
}

// ---------------------------------------------------------------------------
// The Go structs api/common answers with (api/common/internal/model), the
// second witness: openapi.yaml leaves out some fields the API does send (the
// Account fields model/account_contract_test.go names, for one), so a field
// is the API's when the schema or the Go struct of the same name has it.

/**
 * Every struct in the Go files of `dirs`: name -> Map(json key -> { type, omit }),
 * embedded structs flattened; omit is omitempty (sent only when set). Each
 * struct is kept as "pkg.Name" and, for the first package that has it, "Name";
 * a field type that names a struct of its own package is written "pkg.Name".
 */
export function loadGoStructs(dirs) {
  const raw = new Map();
  for (const dir of dirs) {
    const pkg = basename(dir);
    const local = (type) =>
      type.replace(
        /^([*\[\]]*)([A-Z]\w*)$/,
        (_, pre, name) => `${pre}${pkg}.${name}`,
      );
    for (const name of readdirSync(dir).sort()) {
      if (!name.endsWith(".go") || name.endsWith("_test.go")) continue;
      const src = readFileSync(join(dir, name), "utf8");
      for (const m of src.matchAll(/^type (\w+) struct \{\n([\s\S]*?)^\}/gm)) {
        const fields = new Map();
        const embeds = [];
        for (const line of m[2].split("\n")) {
          const tagged =
            /^\s+\w+\s+([^\s`]+)\s+`[^`]*json:"([^",]*)(,[^"]*)?"/.exec(line);
          if (tagged) {
            if (tagged[2] && tagged[2] !== "-") {
              fields.set(tagged[2], {
                type: local(tagged[1]),
                omit: /omitempty|omitzero/.test(tagged[3] ?? ""),
              });
            }
            continue;
          }
          const embed = /^\s+\*?(\w+\.)?([A-Z]\w*)\s*(?:\/\/.*)?$/.exec(line);
          if (embed)
            embeds.push(
              embed[1] ? `${embed[1]}${embed[2]}` : `${pkg}.${embed[2]}`,
            );
        }
        raw.set(`${pkg}.${m[1]}`, { fields, embeds });
        if (!raw.has(m[1])) raw.set(m[1], { fields, embeds });
      }
    }
  }
  const flat = new Map();
  const resolve = (name, seen = new Set()) => {
    if (flat.has(name)) return flat.get(name);
    const entry = raw.get(name);
    if (!entry || seen.has(name)) return new Map();
    seen.add(name);
    const out = new Map();
    for (const e of entry.embeds)
      for (const [k, v] of resolve(e, seen)) out.set(k, v);
    for (const [k, v] of entry.fields) out.set(k, v);
    flat.set(name, out);
    return out;
  };
  for (const name of raw.keys()) resolve(name);
  return flat;
}

/** The struct a Go field type names ("*[]model.StoryMedia" -> "StoryMedia"), and whether it is a list of them. */
export function goTypeRef(field) {
  const type = field?.type;
  if (!type || type.startsWith("map[")) return null;
  const list = /\[\]/.test(type);
  const name = type.replace(/^[*\[\]]+/, "").replace(/^model\./, "");
  return /^(\w+\.)?[A-Z]\w*$/.test(name) ? { name, list } : null;
}

// ---------------------------------------------------------------------------
// Web reader types (src/models/entities/*.ts), read without a TypeScript
// install: exported interfaces, their top-level fields and the text of each
// field's type.

/** Every `export interface Name [extends A, B] { ... }` in a file, with its fields. */
export function readInterfaces(text, file) {
  // Blank out comments, keeping newlines so line numbers hold.
  const src = text
    .replace(/\/\*[\s\S]*?\*\//g, (c) => c.replace(/[^\n]/g, " "))
    .replace(/\/\/[^\n]*/g, (c) => " ".repeat(c.length));
  const out = new Map();
  const head =
    /^(?:export )?interface (\w+)(?:<[^>]*>)?(?: extends ([^{]+))?\s*\{/gm;
  for (const m of src.matchAll(head)) {
    const startLine = src.slice(0, m.index).split("\n").length;
    const fields = parseMembers(
      src,
      m.index + m[0].length,
      startLine + (m[0].match(/\n/g) ?? []).length,
    );
    out.set(m[1], {
      name: m[1],
      file,
      line: startLine,
      extends: m[2] ? m[2].split(",").map((s) => s.trim()) : [],
      fields,
    });
  }
  return out;
}

/**
 * Literal type aliases (`export type StoryReaction = "love" | "fire"`): name ->
 * the alias's type text, so a field typed with one is compared like the union.
 */
export function readAliases(text) {
  const src = text
    .replace(/\/\*[\s\S]*?\*\//g, " ")
    .replace(/\/\/[^\n]*/g, " ");
  const out = new Map();
  for (const m of src.matchAll(/^(?:export )?type (\w+)\s*=\s*([^;{}=]+);/gm)) {
    out.set(m[1], m[2].replace(/\s+/g, " ").trim());
  }
  return out;
}

/**
 * The fields of an object type's body, read from `src` at `from` (just past
 * its `{`) to the matching `}`: name -> { type, optional, line }.
 */
function parseMembers(src, from, firstLine) {
  let line = firstLine;
  const members = [];
  let member = "";
  let memberLine = line;
  let depth = 0;
  for (let i = from; i < src.length; i += 1) {
    const c = src[i];
    if (depth === 0 && c === "}") break;
    if ("{([".includes(c)) depth += 1;
    if ("})]".includes(c)) depth -= 1;
    if (c === "<") depth += 1;
    if (c === ">" && src[i - 1] !== "=") depth -= 1;
    const continues =
      c === "\n" &&
      (/[:|&]\s*$/.test(member) || /^\s*[|&]/.test(src.slice(i + 1, i + 200)));
    if (depth === 0 && !continues && (c === ";" || c === "\n" || c === ",")) {
      if (member.trim())
        members.push({ text: member.trim(), line: memberLine });
      member = "";
      if (c === "\n") line += 1;
      continue;
    }
    if (!member.trim()) memberLine = line;
    if (c === "\n") line += 1;
    member += c;
  }
  if (member.trim()) members.push({ text: member.trim(), line: memberLine });
  const fields = new Map();
  for (const { text, line: at } of members) {
    const fm =
      /^(?:readonly\s+)?["']?([A-Za-z_$][\w$]*)["']?(\?)?\s*:\s*([\s\S]+)$/.exec(
        text,
      );
    if (!fm) continue;
    fields.set(fm[1], {
      type: fm[3].trim(),
      optional: Boolean(fm[2]),
      line: at,
    });
  }
  return fields;
}

/**
 * A field typed with an inline object (`{ a: string } | null`, or a list of
 * one), read as an interface of its own so it is compared like a named one.
 */
function inlineObject(iface, name, field) {
  const parts = unionParts(field.type).filter(
    (p) => p !== "null" && p !== "undefined",
  );
  if (parts.length !== 1) return null;
  let body = parts[0].trim();
  let list = false;
  if (/\[\]$/.test(body)) {
    list = true;
    body = body.replace(/\[\]$/, "").trim();
  }
  body = body.replace(/^\(([\s\S]*)\)$/, "$1").trim();
  // An intersection (StoryAccount & { id: string }): the named parts are
  // extended, the inline parts' fields added.
  const pieces = splitTop(body, "&");
  const ext = [];
  const fields = new Map();
  for (const piece of pieces) {
    if (piece.startsWith("{") && piece.endsWith("}")) {
      for (const [k, v] of parseMembers(piece, 1, field.line)) fields.set(k, v);
    } else if (/^\w+$/.test(piece)) ext.push(piece);
    else return null;
  }
  if (fields.size === 0 && (pieces.length < 2 || ext.length === 0)) return null;
  return {
    list,
    iface: {
      name: `${iface.name}.${name}`,
      file: iface.file,
      line: field.line,
      extends: ext,
      fields,
    },
  };
}

/** Splits a type on a top-level separator (`|` or `&`). */
function splitTop(type, sep) {
  const parts = [];
  let d = 0;
  let cur = "";
  for (const c of type) {
    if ("{(<[".includes(c)) d += 1;
    if ("})>]".includes(c)) d -= 1;
    if (c === sep && d === 0) {
      parts.push(cur.trim());
      cur = "";
      continue;
    }
    cur += c;
  }
  if (cur.trim()) parts.push(cur.trim());
  return parts.filter(Boolean);
}

/** Splits a type on top-level `|`. */
function unionParts(type) {
  const parts = [];
  let d = 0;
  let cur = "";
  for (const c of type) {
    if ("{(<[".includes(c)) d += 1;
    if ("})>]".includes(c)) d -= 1;
    if (c === "|" && d === 0) {
      parts.push(cur.trim());
      cur = "";
      continue;
    }
    cur += c;
  }
  if (cur.trim()) parts.push(cur.trim());
  return parts.filter(Boolean);
}

/**
 * What a TS field type says about the JSON: its kinds and, when it names an
 * interface (or an array of one), that interface.
 */
export function tsShape(type, interfaces, depth = 0) {
  const kinds = new Set();
  let ref = null;
  let itemRef = null;
  // The literal values the web allows ("photo" | "video"); null once any part
  // is an open string or number.
  let literals = new Set();
  let itemLiterals = null;
  const aliases = interfaces.aliases ?? new Map();
  const none = {
    kinds: new Set(),
    ref: null,
    itemRef: null,
    literals: null,
    itemLiterals: null,
  };
  for (const raw of unionParts(type)) {
    const p = /\[\]$/.test(raw) ? raw : raw.replace(/^\(|\)$/g, "").trim();
    if (p === "null") kinds.add("null");
    else if (p === "undefined") continue;
    else if (/^["'`]/.test(p)) {
      kinds.add("string");
      literals?.add(p.slice(1, -1));
    } else if (p === "string") {
      kinds.add("string");
      literals = null;
    } else if (/^-?\d/.test(p)) {
      kinds.add("number");
      literals?.add(Number(p));
    } else if (p === "number") {
      kinds.add("number");
      literals = null;
    } else if (p === "boolean" || p === "true" || p === "false") {
      kinds.add("boolean");
      literals = null;
    } else if (aliases.has(p) && depth < 4) {
      const a = tsShape(aliases.get(p), interfaces, depth + 1);
      if (a.kinds.size === 0) return none;
      for (const k of a.kinds) kinds.add(k);
      if (a.literals && literals) for (const v of a.literals) literals.add(v);
      else literals = null;
      ref ??= a.ref;
      itemRef ??= a.itemRef;
      itemLiterals ??= a.itemLiterals;
    } else if (
      /\[\]$/.test(p) ||
      /^(?:readonly\s+)?(?:Array|ReadonlyArray)</.test(p)
    ) {
      kinds.add("array");
      literals = null;
      const inner = p
        .replace(/^(?:readonly\s+)?(?:Array|ReadonlyArray)<([\s\S]+)>$/, "$1")
        .replace(/\[\]$/, "")
        .replace(/^\(|\)$/g, "")
        .trim();
      if (interfaces.has(inner)) itemRef = inner;
      else {
        const items = tsShape(inner, interfaces, depth + 1);
        if (items.literals && items.literals.size > 0)
          itemLiterals = items.literals;
      }
    } else if (
      p.startsWith("{") ||
      p.startsWith("Record<") ||
      splitTop(p, "&").length > 1
    ) {
      kinds.add("object");
      literals = null;
    } else if (interfaces.has(p)) {
      kinds.add("object");
      literals = null;
      ref = p;
    } else {
      return none; // an alias we do not follow
    }
  }
  if (literals && literals.size === 0) literals = null;
  return { kinds, ref, itemRef, literals, itemLiterals };
}

/** All fields of an interface, its `extends` included. */
export function allFields(iface, interfaces, seen = new Set()) {
  const out = new Map();
  if (!iface || seen.has(iface.name)) return out;
  seen.add(iface.name);
  for (const base of iface.extends) {
    const name = base.replace(/<.*$/, "").trim();
    for (const [k, v] of allFields(interfaces.get(name), interfaces, seen))
      out.set(k, v);
  }
  for (const [k, v] of iface.fields) out.set(k, v);
  return out;
}

/**
 * Compares one reader interface with an API answer: every field the web
 * declares is a property the API sends (in the schema, or in the Go struct of
 * the same name), of a kind the API sends, and nested reader types follow the
 * nested answers the same way. Returns findings with file:line.
 *
 * ctx: { spec, interfaces, go } (go: loadGoStructs output, may be empty).
 */
export function compareReader(
  ctx,
  iface,
  schema,
  goName,
  where,
  seen = new Set(),
) {
  const { spec, interfaces, go } = ctx;
  const findings = [];
  const key = `${iface.name}@${where}`;
  if (seen.has(key)) return findings;
  seen.add(key);
  const s = schema ? deref(spec, schema) : null;
  const goFields = goName ? go.get(goName) : undefined;
  if (s && openObject(spec, s) && !goFields) return findings;
  if (!s && !goFields) return findings;
  const props = s ? schemaProps(spec, s).props : {};
  const refName = (prop) =>
    prop?.$ref?.startsWith("#/components/schemas/")
      ? prop.$ref.slice("#/components/schemas/".length)
      : null;
  for (const [name, field] of allFields(iface, interfaces)) {
    const at = `${iface.file}:${field.line}`;
    const prop = props[name];
    const goType = goFields?.get(name);
    if (!prop && goType === undefined) {
      findings.push(
        `${at} ${iface.name}.${name}: the API's ${where} has no ${name}`,
      );
      continue;
    }
    const shape = tsShape(field.type, interfaces);
    if (prop) {
      const kinds = schemaKinds(spec, prop);
      const want = [...shape.kinds].filter((k) => k !== "null");
      if (
        want.length > 0 &&
        kinds.size > 0 &&
        !want.some((k) => kinds.has(k))
      ) {
        findings.push(
          `${at} ${iface.name}.${name}: web reads ${want.join("|")}, the API's ${where}.${name} is ${[...kinds].join("|")}`,
        );
        continue;
      }
      // A value the web allows that the API never sends or takes ("heart").
      const p = deref(spec, prop);
      const allowed =
        (shape.literals ? p.enum : null) ??
        (shape.itemLiterals ? deref(spec, p.items ?? {}).enum : null);
      const mine = shape.literals ?? shape.itemLiterals;
      if (allowed && mine) {
        const extra = [...mine].filter((v) => !allowed.includes(v));
        if (extra.length > 0) {
          findings.push(
            `${at} ${iface.name}.${name}: web allows ${JSON.stringify(extra)}, the API's ${where}.${name} is one of ${JSON.stringify(allowed.filter((v) => v !== null))}`,
          );
          continue;
        }
      }
    }
    const nestedGo = goTypeRef(goType);
    const inline =
      shape.ref || shape.itemRef ? null : inlineObject(iface, name, field);
    const innerIface =
      inline?.iface ?? interfaces.get(shape.ref ?? shape.itemRef);
    if (!innerIface) continue;
    const isList = inline ? inline.list : Boolean(shape.itemRef);
    let innerSchema = prop ?? null;
    if (isList && innerSchema)
      innerSchema = deref(spec, innerSchema).items ?? null;
    const innerGo =
      (nestedGo && go.has(nestedGo.name) ? nestedGo.name : null) ??
      (innerSchema && go.has(refName(innerSchema))
        ? refName(innerSchema)
        : null);
    findings.push(
      ...compareReader(
        ctx,
        innerIface,
        innerSchema,
        innerGo,
        `${where}.${name}${isList ? "[]" : ""}`,
        seen,
      ),
    );
  }
  return findings;
}

// ---------------------------------------------------------------------------
// The repositories (src/models/repositories) say which reader type each route
// is read into: apiFetch<Type>("/v1/path", { method }). That ties a reader to
// its route's answer whatever the reader is called.

function readBalanced(text, i, open, close) {
  let depth = 0;
  const start = i;
  for (; i < text.length; i += 1) {
    if (text[i] === open) depth += 1;
    if (text[i] === close && text[i - 1] !== "=") {
      depth -= 1;
      if (depth === 0) return { body: text.slice(start + 1, i), end: i + 1 };
    }
  }
  return null;
}

/** Every apiFetch<T>(path, { method }) in a file: { type, method, path, line }. */
export function readApiCalls(text) {
  const out = [];
  for (const m of text.matchAll(/\bapiFetch\s*[<(]/g)) {
    const at = m.index + "apiFetch".length;
    const generic =
      text[m.index + m[0].length - 1] === "<"
        ? readBalanced(text, at, "<", ">")
        : { body: "unknown", end: m.index + m[0].length - 1 };
    if (!generic) continue;
    let i = generic.end;
    while (/\s/.test(text[i])) i += 1;
    if (text[i] !== "(") continue;
    const argsStart = i;
    const args = readBalanced(text, i, "(", ")")?.body ?? "";
    i += 1;
    while (/\s/.test(text[i])) i += 1;
    const quote = text[i];
    if (!"`\"'".includes(quote)) continue;
    let path = "";
    for (i += 1; i < text.length && text[i] !== quote; i += 1) {
      if (quote === "`" && text[i] === "$" && text[i + 1] === "{") {
        const expr = readBalanced(text, i + 1, "{", "}");
        if (!expr) break;
        path += "{p}";
        i = expr.end - 1;
        continue;
      }
      path += text[i];
    }
    const method = /method:\s*["'](\w+)["']/.exec(args)?.[1] ?? "GET";
    // The request body: `json: input` (the function's own typed parameter)
    // or an inline literal `json: { a, b: x, ...input }` (its keys, plus the
    // fields of each spread parameter's type).
    const fn = enclosingFunction(text, m.index);
    const paramType = (name) => {
      const before = text.slice(fn.start, m.index);
      const decls = [
        ...before.matchAll(new RegExp(`[(,]\\s*${name}\\??\\s*:\\s*`, "g")),
      ];
      const last = decls.at(-1);
      if (!last) return null;
      // The whole type, up to the `,` `)` or `=` that ends the parameter.
      let d = 0;
      let t = "";
      const from = fn.start + last.index + last[0].length;
      for (let k = from; k < text.length; k += 1) {
        const c = text[k];
        const ends =
          c === "," || c === ")" || (c === "=" && text[k + 1] !== ">");
        if (d === 0 && ends) break;
        if ("{(<[".includes(c)) d += 1;
        if ("})]".includes(c) || (c === ">" && text[k - 1] !== "=")) d -= 1;
        t += c;
      }
      t = t
        .replace(/\s+/g, " ")
        .trim()
        .replace(/^\|\s*/, "");
      return t || null;
    };
    let body = null;
    let inline = null;
    let ident = /\bjson:\s*(\w+)\s*[,}]/.exec(args)?.[1] ?? null;
    if (ident) body = paramType(ident);
    const lit = /\bjson:\s*\{/.exec(args);
    // Any other form (a ternary, a call, `x as T`, shorthand `json`) is not
    // read: it is reported, never passed.
    // Only an options key named json, never "json" in a path or a header.
    if (!ident && !lit && /[{,]\s*json\s*(?::|[,}])/.test(args))
      ident = "<expression>";
    if (lit) {
      const open = args.indexOf("{", lit.index);
      const b = readBalanced(args, open, "{", "}")?.body;
      if (b !== undefined) {
        inline = { keys: [], spreads: [] };
        for (const part of splitValues(b.replace(/\n/g, " "), ",")) {
          const sp = /^\.\.\.\s*(\w+)$/.exec(part);
          if (sp) inline.spreads.push({ name: sp[1], type: paramType(sp[1]) });
          else if (/^\.\.\.\s*\(/.test(part)) {
            // `...(cond ? { k: v } : {})`: each branch must be a literal; its
            // keys count, each optional. Any other branch is not read.
            const inner = part.replace(/^\.\.\.\s*\(([\s\S]*)\)$/, "$1");
            const q = splitValues(inner, "?");
            const branches = q.length === 2 ? splitValues(q[1], ":") : [];
            const ok =
              branches.length === 2 &&
              branches.every((br) => br.startsWith("{") && br.endsWith("}"));
            if (!ok) inline.spreads.push({ name: part.slice(3), type: null });
            else
              for (const br of branches)
                for (const kv of splitValues(br.slice(1, -1), ",")) {
                  const k = keyOf(kv);
                  if (k) inline.keys.push(k);
                  else if (kv.trim())
                    inline.spreads.push({ name: kv, type: null });
                }
          } else if (/^\.\.\./.test(part))
            inline.spreads.push({ name: part.slice(3), type: null });
          else {
            const k = keyOf(part);
            if (k) inline.keys.push(k);
            else inline.spreads.push({ name: part, type: null });
          }
        }
      }
    }
    out.push({
      type: generic.body.trim(),
      method,
      path: path.split("?")[0],
      line: text.slice(0, m.index).split("\n").length,
      body,
      bodyIdent: ident ?? null,
      inline,
      fn: fn.name,
      argsStart,
      argsEnd: argsStart + args.length + 2,
    });
  }
  return out;
}

/**
 * The reader a call's type names and the schema it reads: Page<X> reads the
 * items of the answer, X[] each element, X the answer. Null when the type is
 * not one reader interface or the route documents no answer.
 */
export function readerOfCall(spec, call, interfaces) {
  let type = call.type.replace(/\s*\|\s*(undefined|null)\b/g, "").trim();
  let wrap = "one";
  const page =
    /^Page<(\w+)>$/.exec(type) ??
    /^\{\s*items\s*:\s*(\w+)\[\]\s*;?\s*\}$/.exec(type);
  if (page) {
    type = page[1];
    wrap = "page";
  } else if (/^\w+\[\]$/.test(type)) {
    type = type.slice(0, -2);
    wrap = "list";
  }
  if (!interfaces.has(type)) return null;
  const segments = call.path
    .split("/")
    .filter(Boolean)
    .map((seg) =>
      seg.includes("{p}") && seg !== "{p}" ? seg.replace(/\{p\}/g, "") : seg,
    );
  const template = matchPath(spec, `/api/${segments.join("/")}`);
  if (!template) return null;
  let schema = responseSchema(spec, call.method, template);
  if (!schema) return null;
  if (wrap === "page") schema = schemaProps(spec, schema).props.items;
  if (wrap === "page" || wrap === "list")
    schema = schema && deref(spec, schema).items;
  if (!schema) return null;
  return { iface: type, schema, template, method: call.method };
}

/** The schema of a route's JSON request body, or null. */
export function requestSchema(spec, method, path) {
  const op = spec.paths?.[path]?.[method.toLowerCase()];
  const body = deref(spec, op?.requestBody);
  return body?.content?.["application/json"]?.schema ?? null;
}

/**
 * The request body a call sends and the schema it must meet: the call's
 * `json:` parameter type (a named interface or an inline object) and the
 * route's request schema. Null when either is unknown.
 */
export function bodyOfCall(spec, call, interfaces, file) {
  if (call.method === "GET") return null;
  if (!call.body && !call.bodyIdent && !call.inline) return null;
  const segments = call.path
    .split("/")
    .filter(Boolean)
    .map((seg) =>
      seg.includes("{p}") && seg !== "{p}" ? seg.replace(/\{p\}/g, "") : seg,
    );
  const template = matchPath(spec, `/api/${segments.join("/")}`);
  if (!template)
    return {
      unresolved: "a route the spec does not name",
      template: call.path,
      method: call.method,
    };
  const schema = requestSchema(spec, call.method, template);
  if (!schema)
    return {
      unresolved: "a body the spec does not document",
      template,
      method: call.method,
    };
  if (call.inline) {
    const fields = new Map();
    for (const sp of call.inline.spreads) {
      const base = sp.type
        ? resolveBody(sp.type, interfaces, file, call, template)
        : null;
      if (!base)
        return { unresolved: `...${sp.name}`, template, method: call.method };
      for (const [k, v] of allFields(base, interfaces)) fields.set(k, v);
    }
    // An inline key's value type is not read: only that the API takes the key.
    for (const k of call.inline.keys)
      fields.set(k, { type: "unknown", optional: true, line: call.line });
    const base = (file.split("/").pop() ?? file)
      .replace(/\.ts$/, "")
      .replace(/-(\w)/g, (_, c) => c.toUpperCase());
    return {
      iface: {
        name: `${base}.${call.fn ?? "call"}`,
        file,
        line: call.line,
        extends: [],
        fields,
      },
      schema,
      template,
      method: call.method,
    };
  }
  if (!call.body)
    return {
      unresolved: `${call.bodyIdent} (no typed parameter found)`,
      template,
      method: call.method,
    };
  const iface = resolveBody(call.body, interfaces, file, call, template);
  if (!iface) return { unresolved: call.body, template, method: call.method };
  return { iface, schema, template, method: call.method };
}

/**
 * The interface a body type text stands for: a named interface, an inline
 * object, Partial<X> (X's fields: a partial body sends a subset), Omit<X, K>
 * (X's fields less K), or an alias of one of these. Null when unknown.
 */
function resolveBody(type, interfaces, file, call, template, depth = 0) {
  const aliases = interfaces.aliases ?? new Map();
  const t = type.trim();
  if (depth > 4) return null;
  if (interfaces.has(t)) return interfaces.get(t);
  if (aliases.has(t))
    return resolveBody(
      aliases.get(t),
      interfaces,
      file,
      call,
      template,
      depth + 1,
    );
  if (t.startsWith("{") && t.endsWith("}")) {
    return {
      name: `${call.method} ${template} body`,
      file,
      line: call.line,
      extends: [],
      fields: parseMembers(t, 1, call.line),
    };
  }
  const both = splitTop(t, "&");
  if (both.length > 1) {
    const fields = new Map();
    for (const u of both) {
      const r = resolveBody(u, interfaces, file, call, template, depth + 1);
      if (!r) return null;
      for (const [k, v] of allFields(r, interfaces)) fields.set(k, v);
    }
    return {
      name: `${call.method} ${template} body`,
      file,
      line: call.line,
      extends: [],
      fields,
    };
  }
  const union = splitTop(t, "|");
  if (union.length > 1) {
    const fields = new Map();
    for (const u of union) {
      const r = resolveBody(u, interfaces, file, call, template, depth + 1);
      if (!r) return null;
      for (const [k, v] of allFields(r, interfaces))
        fields.set(k, { ...v, optional: true });
    }
    return {
      name: `${call.method} ${template} body`,
      file,
      line: call.line,
      extends: [],
      fields,
    };
  }
  const g = /^(Partial|Required|Readonly)<([\s\S]+)>$/.exec(t);
  if (g) return resolveBody(g[2], interfaces, file, call, template, depth + 1);
  const o = /^(Omit|Pick)<\s*([\s\S]+?)\s*,\s*([\s\S]+)>$/.exec(t);
  if (o) {
    const base = resolveBody(o[2], interfaces, file, call, template, depth + 1);
    if (!base) return null;
    const keys = new Set([...o[3].matchAll(/["'](\w+)["']/g)].map((k) => k[1]));
    const fields = new Map();
    for (const [k, v] of allFields(base, interfaces)) {
      if ((o[1] === "Omit") !== keys.has(k)) fields.set(k, v);
    }
    return {
      name: `${base.name} (${o[1]})`,
      file: base.file,
      line: base.line,
      extends: [],
      fields,
    };
  }
  return null;
}

/**
 * The function an index sits in: the nearest earlier line that starts one
 * (`export const f =`, `function f(`, or a repository method `  f: (` /
 * `  async f(`), with its name. A body's parameter is looked up from there
 * only, never in an earlier function.
 */
export function enclosingFunction(text, index) {
  const head =
    /\n(?:export\s+)?(?:async\s+)?(?:function\s+(\w+)|const\s+(\w+)\s*=|  (?:async\s+)?(\w+)\s*(?::\s*(?:async\s*)?(?:<[^>]*>\s*)?\(|=\s*(?:async\s*)?\()|  (?:async\s+)?(?!(?:if|for|while|switch|catch|return|await)\b)(\w+)\s*\([^;\n]*\)\s*(?::[^;\n{]*)?\{[ \t]*(?=\n))/g;
  let found = { start: 0, name: null };
  for (const m of text.slice(0, index).matchAll(head)) {
    found = { start: m.index, name: m[1] ?? m[2] ?? m[3] ?? m[4] };
  }
  return found;
}

/** An object literal member's key (`a`, `a: x`, `"a": x`), or null. */
function keyOf(part) {
  return (
    /^["']?([A-Za-z_$][\w$]*)["']?\s*(?::|$)/.exec(part.trim())?.[1] ?? null
  );
}

/**
 * Splits a value expression on a top-level separator: brackets nest, strings
 * and template literals are skipped, `<` `>` and `=>` are not brackets.
 */
function splitValues(text, sep) {
  const parts = [];
  let d = 0;
  let cur = "";
  let quote = null;
  for (let k = 0; k < text.length; k += 1) {
    const c = text[k];
    if (quote) {
      cur += c;
      if (c === "\\") {
        cur += text[k + 1] ?? "";
        k += 1;
      } else if (c === quote) quote = null;
      continue;
    }
    if (c === '"' || c === "'" || c === "`") {
      quote = c;
      cur += c;
      continue;
    }
    if ("{([".includes(c)) d += 1;
    if ("})]".includes(c)) d -= 1;
    // `a?.b` and `a ?? b` are not a ternary's `?`.
    const ternaryQ =
      c === "?" &&
      text[k + 1] !== "." &&
      text[k + 1] !== "?" &&
      text[k - 1] !== "?";
    if (d === 0 && c === sep && (sep !== "?" || ternaryQ)) {
      parts.push(cur.trim());
      cur = "";
      if (sep === "?") {
        parts.push(text.slice(k + 1).trim());
        return parts;
      }
      continue;
    }
    cur += c;
  }
  if (cur.trim()) parts.push(cur.trim());
  return parts.filter(Boolean);
}
