#!/usr/bin/env node
/**
 * check:ui-standard — holds the web UI standard (web-ui-standard.md).
 * Exit 0 clean, 3 findings, 1 the script broke (including a scan that read
 * nothing). Root is the folder above scripts/ (or argv[2] for the tests).
 *
 * Rules:
 *   raw-element      <button>, <input>, <select>, <textarea> only inside the
 *                    standard parts listed in RAW_OK
 *   off-token        arbitrary text sizes, radii, spacing and colours (a file
 *                    marked "ui-standard: px-locked" may keep px spacing and radii)
 *   mixed-input      underline (line) fields beside boxed fields
 *   two-primaries    more than one primary Button in a ButtonGroup
 *   stacked-buttons  two or more Buttons stacked in a column
 *   button-size      a Button height override, or mixed sizes in a group
 *   lookalike        a Pressable dressed as a button (use Button)
 *   duplicate        one component name exported from two files
 *   icon-library     an import of the icon library (@phosphor-icons/react or
 *                    lucide-react) outside src/components/icons
 */
import { existsSync, readdirSync, readFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, relative, sep } from "node:path";
import { fileURLToPath } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const ROOT = process.argv[2] ?? join(here, "..");
const require = createRequire(join(here, "..", "package.json"));
const ts = require("typescript");

/** The standard parts: the only files that may hold the raw element. */
const RAW_OK = {
  button: [
    "Button",
    "IconButton",
    "Pressable",
    "Chip",
    "Switch",
    "Input",
    "Select",
    "SearchSelect",
  ],
  input: ["Input", "FileInput", "BareInput", "Switch"],
  select: [],
  textarea: ["Input", "BareInput"],
};
const PARTS = "src/components/ui/";

const files = [];
(function walk(dir) {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isDirectory()) {
      if (e.name === "node_modules" || e.name === "generated") continue;
      walk(p);
    } else if (/\.tsx$/.test(e.name) && !/\.test\.tsx$/.test(e.name)) {
      files.push(p);
    }
  }
})(join(ROOT, "src"));

if (files.length === 0) {
  console.error("check:ui-standard — read 0 files");
  process.exit(1);
}

const findings = [];
const add = (rule, file, node, sf, msg) => {
  const line = node
    ? sf.getLineAndCharacterOfPosition(node.getStart(sf)).line + 1
    : 0;
  findings.push({ rule, where: `${relative(ROOT, file)}:${line}`, msg });
};

const exportsSeen = new Map();

const classText = (opening) => {
  const attr = opening.attributes.properties.find(
    (a) => ts.isJsxAttribute(a) && a.name.getText() === "className",
  );
  if (!attr || !attr.initializer) return "";
  return attr.initializer.getText();
};
const attrText = (opening, name) => {
  const attr = opening.attributes.properties.find(
    (a) => ts.isJsxAttribute(a) && a.name.getText() === name,
  );
  if (!attr) return null;
  if (!attr.initializer) return "true";
  return attr.initializer.getText().replace(/^[{"']+|[}"']+$/g, "");
};
const tagName = (el) =>
  (ts.isJsxElement(el) ? el.openingElement : el).tagName.getText();
const opening = (el) => (ts.isJsxElement(el) ? el.openingElement : el);

/** Two Buttons side by side in a column: adjacent children that are (or
 * conditionally render) a Button, ignoring blank text between them. */
function adjacentButtons(children) {
  const isButtonish = (node) => {
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      return tagName(node) === "Button";
    }
    if (ts.isJsxExpression(node) && node.expression)
      return isButtonish(node.expression);
    if (ts.isParenthesizedExpression(node)) return isButtonish(node.expression);
    if (ts.isBinaryExpression(node)) return isButtonish(node.right);
    if (ts.isConditionalExpression(node)) {
      return isButtonish(node.whenTrue) || isButtonish(node.whenFalse);
    }
    return false;
  };
  const kids = children.filter(
    (c) => !(ts.isJsxText(c) && c.getText().trim() === ""),
  );
  let run = 0;
  for (const c of kids) {
    run = isButtonish(c) ? run + 1 : 0;
    if (run >= 2) return true;
  }
  return false;
}

function buttonsIn(children) {
  const visit = (node) => {
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      return tagName(node) === "Button" ? [node] : [];
    }
    if (ts.isJsxFragment(node)) return node.children.flatMap(visit);
    if (ts.isJsxExpression(node) && node.expression)
      return visit(node.expression);
    if (ts.isParenthesizedExpression(node)) return visit(node.expression);
    if (ts.isBinaryExpression(node)) return visit(node.right);
    if (ts.isConditionalExpression(node)) {
      const t = visit(node.whenTrue);
      const f = visit(node.whenFalse);
      return t.length >= f.length ? t : f;
    }
    return [];
  };
  return children.flatMap(visit);
}

const isPrimary = (b) => {
  const kind = attrText(opening(b), "kind");
  return kind === null || kind === "primary";
};

const OFF_TOKEN = [
  [/\btext-\[[0-9.]+(px|rem)\]/g, "arbitrary text size"],
  [/\brounded(-[a-z]{1,2})?-\[[^\]]+\]/g, "arbitrary radius"],
  [
    /\b(?:p|px|py|pt|pb|ps|pe|m|mx|my|mt|mb|ms|me|gap|gap-x|gap-y|space-x|space-y)-\[[0-9.]+(?:px|rem)\]/g,
    "arbitrary spacing",
  ],
  [
    /\b(?:bg|text|border|ring|fill|stroke|from|to|via|shadow|outline|divide)-\[(?:#|rgb|hsl|oklch)[^\]]*\]/g,
    "off-token colour",
  ],
];

const DUP_IGNORE = new Set(["default"]);

/** One cheap text test per shared part: a class string that redraws it. Each
 * part's own file is exempt (COPY_HOME). */
const COPY_HOME =
  /^src\/components\/ui\/(IconButton|Banner|StatusPill|Tabs|Sheet|ErrorState|EmptyState|CommentRow|RemoveBadge|CarouselControls|MediaToolButton)\.tsx$/;
/** Components that were folded into one shared part: a function of the same
 * name anywhere else is a copy coming back. Value: the one file that may
 * declare it. */
const FOLDED = {
  PaneHeader: "-",
  LivePageHeader: "-",
  AdsPageHeader: "-",
  AdsHeader: "-",
  PhoneBackHeader: "-",
  MeasurementsHeader: "-",
  ReportPaneHeader: "-",
  BannerRow: "src/components/ui/NoticeRow.tsx",
  Notice: "-",
  PaneError: "-",
  AdsState: "-",
  VaultDialog: "-",
  CreatorDialog: "-",
  FeedTabs: "-",
  ConfirmDialog: "src/components/ui/ConfirmDialog.tsx",
  CommentRow: "src/components/ui/CommentRow.tsx",
  StatePill: "src/components/trade/wholesale-parts.tsx",
  MediaTile: "src/components/ui/MediaTile.tsx",
  SectionTitle: "-",
  SectionHead: "src/components/ui/SectionHead.tsx",
  CreatorState: "-",
  DesignerOnlyState: "-",
  CameraAccessState: "src/components/create/CameraAccessState.tsx",
  Tool: "-",
  Chips: "-",
  HeightUnitSwitch: "-",
  UnitSwitch: "src/components/ui/UnitSwitch.tsx",
  LineBone: "src/components/ui/Skeleton.tsx",
  Skeleton: "src/components/ui/Skeleton.tsx",
  TextRowsSkeleton: "src/components/ui/Skeleton.tsx",
};
/** Roles drawn by one part; the listed files are not folded yet. */
const ROLE_HOME = {
  tablist: [
    "src/components/ui/TabList.tsx",
    "src/components/ui/CodeSnippetTabs.tsx",
    "src/components/landing/open-source/CodeSnippet.tsx",
  ],
  menuitem: ["src/components/ui/Popover.tsx"],
};
/** The one dialog shell: Radix dialog content on the elevated ground. */
const DIALOG_SHELL_HOME = "src/components/ui/Sheet.tsx";

const COPY_RULES = [
  [
    "badge-button-copy",
    (s) =>
      /\bsize-7\b/.test(s) &&
      /\bplace-items-center\b/.test(s) &&
      /\brounded-pill\b/.test(s) &&
      /\b(bg-scrim|bg-media-pill|bg-bg-elev\/90)/.test(s),
    "28px round badge control drawn by hand; use RemoveBadge, CarouselControls or IconButton",
  ],
  [
    "icon-button-copy",
    (s) =>
      /\bplace-items-center\b/.test(s) &&
      /\brounded-pill\b/.test(s) &&
      /\b(size-(9|10|11|12)|min-h-11)\b/.test(s) &&
      /\bhover:bg-/.test(s),
    "round icon control drawn by hand; use IconButton or iconButtonClass",
  ],
  [
    "pill-copy",
    (s) =>
      /\binline-flex\b/.test(s) &&
      /\bh-6\b/.test(s) &&
      /\brounded-pill\b/.test(s) &&
      /\bpx-(2|2\.5|3)\b/.test(s) &&
      /\btext-(micro|caption)\b/.test(s) &&
      /\bfont-semibold\b/.test(s) &&
      /\b(bg-|border)/.test(s),
    "status pill drawn by hand; use PillBadge or StatusPill",
  ],
];

for (const file of files) {
  const rel = relative(ROOT, file).split(sep).join("/");
  const text = readFileSync(file, "utf8");
  const sf = ts.createSourceFile(
    file,
    text,
    ts.ScriptTarget.Latest,
    true,
    ts.ScriptKind.TSX,
  );
  const base = rel.replace(/^.*\//, "").replace(/\.tsx$/, "");
  const inParts = rel.startsWith(PARTS);

  // off-token + mixed-input: scanned over the text of the file
  const pxLocked = text.includes("ui-standard: px-locked");
  for (const [re, label] of OFF_TOKEN) {
    if (
      pxLocked &&
      (label === "arbitrary spacing" || label === "arbitrary radius")
    )
      continue;
    for (const m of text.matchAll(re)) {
      const line = text.slice(0, m.index).split("\n").length;
      findings.push({
        rule: "off-token",
        where: `${rel}:${line}`,
        msg: `${label} ${m[0]}`,
      });
    }
  }
  for (const m of text.matchAll(
    /lineInputClass|LineField|variant="line"|border-0 border-b/g,
  )) {
    const line = text.slice(0, m.index).split("\n").length;
    findings.push({
      rule: "mixed-input",
      where: `${rel}:${line}`,
      msg: `underline field (${m[0]}); every field is boxed`,
    });
  }

  const walk = (node) => {
    if (
      ts.isJsxAttribute(node) &&
      node.initializer &&
      ts.isStringLiteral(node.initializer) &&
      node.name.getText() === "role" &&
      ROLE_HOME[node.initializer.text] &&
      !ROLE_HOME[node.initializer.text].includes(rel)
    ) {
      add(
        "folded-copy",
        file,
        node,
        sf,
        `role="${node.initializer.text}" drawn by hand; use ${node.initializer.text === "tablist" ? "TabList" : "MenuItem"}`,
      );
    }
    if (
      (ts.isFunctionDeclaration(node) && node.name) ||
      (ts.isVariableDeclaration(node) &&
        ts.isIdentifier(node.name) &&
        node.initializer &&
        (ts.isArrowFunction(node.initializer) ||
          ts.isFunctionExpression(node.initializer)))
    ) {
      const fname = node.name.getText();
      if (FOLDED[fname] && FOLDED[fname] !== rel) {
        add(
          "folded-copy",
          file,
          node,
          sf,
          `${fname} was folded into one shared part; do not draw it again`,
        );
      }
    }
    if (ts.isJsxElement(node) || ts.isJsxSelfClosingElement(node)) {
      const name = tagName(node);
      const open = opening(node);
      const cls = classText(open);
      const lower = name.toLowerCase();
      if (
        /Dialog\.Content$/.test(name) &&
        /\bbg-bg-elev\b/.test(cls) &&
        rel !== DIALOG_SHELL_HOME
      ) {
        add(
          "folded-copy",
          file,
          node,
          sf,
          "a dialog shell drawn by hand; use Sheet (or ConfirmDialog)",
        );
      }
      if (["button", "input", "select", "textarea"].includes(name)) {
        const okFiles = RAW_OK[lower];
        if (!(inParts && okFiles.includes(base))) {
          add(
            "raw-element",
            file,
            node,
            sf,
            `raw <${name}> outside the standard parts`,
          );
        }
      }
      if (name === "Button" || name === "IconButton") {
        if (/(^|[\s"'`:])(h|min-h|max-h|size)-/.test(cls)) {
          add(
            "button-size",
            file,
            node,
            sf,
            `${name} height override; use size="md" or "sm"`,
          );
        }
      }
      if (name === "Link" || name === "a") {
        const row =
          /\btext-start\b|\bflex-col\b|\bon-media|\bbg-media-pill\b|\bscrim\b/.test(
            cls,
          );
        if (
          !row &&
          /\bh-(7|8|9|10|11|12)\b/.test(cls) &&
          /\brounded-(card|pill)\b/.test(cls) &&
          /\bfont-(semibold|bold)\b/.test(cls) &&
          /\b(px-\d|w-\d|w-full|flex-1)/.test(cls)
        ) {
          add(
            "lookalike",
            file,
            node,
            sf,
            "Link dressed as a button; use ButtonLink",
          );
        }
      }
      if (name === "Pressable") {
        const row =
          /\btext-start\b|\bflex-col\b|\btnum\b|\bon-media|\bbg-media-pill\b|\bscrim\b/.test(
            cls,
          );
        const hasH = /\bh-\d+\b/.test(cls);
        const px = /\bpx-\d/.test(cls);
        const label = /\bfont-(semibold|bold)\b/.test(cls);
        const filled =
          /\bbg-(accent|error|success)\b(?!\/)/.test(cls) && hasH && px && !row;
        const outlined =
          /\bborder\b/.test(cls) &&
          /\brounded-(card|pill)\b/.test(cls) &&
          hasH &&
          px &&
          label &&
          !row;
        const tonal =
          /\bbg-(border\/30|raised)\b/.test(cls) && hasH && px && label && !row;
        const pill =
          /\brounded-pill\b/.test(cls) &&
          /\bh-(7|8|9)\b/.test(cls) &&
          px &&
          /\btext-(micro|caption)\b/.test(cls) &&
          label &&
          !row;
        const icon =
          /\bsize-(9|10|11|12)\b/.test(cls) &&
          /\bplace-items-center\b/.test(cls) &&
          /\brounded-pill\b/.test(cls) &&
          /\b(bg-accent|hover:bg-|active:bg-)/.test(cls) &&
          !row;
        const lookalike = filled || outlined || tonal || pill || icon;
        if (lookalike) {
          add(
            "lookalike",
            file,
            node,
            sf,
            "Pressable dressed as a button; use Button, IconButton or Chip",
          );
        }
      }
      if (ts.isJsxElement(node)) {
        if (name === "ButtonGroup") {
          const bs = buttonsIn(node.children);
          if (bs.filter(isPrimary).length > 1) {
            add(
              "two-primaries",
              file,
              node,
              sf,
              "more than one primary Button in a group",
            );
          }
          const sizes = new Set(
            bs.map((b) => attrText(opening(b), "size") ?? "md"),
          );
          if (sizes.size > 1) {
            add(
              "button-size",
              file,
              node,
              sf,
              "mismatched Button sizes in one group",
            );
          }
        } else if (
          /\bflex-col\b/.test(cls) &&
          !/\b(sm|md|lg|xl|@[a-z0-9\[\]]+):flex-row\b/.test(cls)
        ) {
          if (adjacentButtons(node.children)) {
            add(
              "stacked-buttons",
              file,
              node,
              sf,
              "Buttons stacked in a column; use ButtonGroup",
            );
          }
        } else if (/\bspace-y-|\bgrid\b/.test(cls) && !/grid-cols-/.test(cls)) {
          if (adjacentButtons(node.children)) {
            add(
              "stacked-buttons",
              file,
              node,
              sf,
              "Buttons stacked; use ButtonGroup",
            );
          }
        }
      }
    }
    // hand-built copies of a shared part, found in any string of the class text
    if (
      (ts.isStringLiteralLike(node) || ts.isTemplateHead(node)) &&
      !COPY_HOME.test(rel)
    ) {
      const str = node.text;
      for (const [rule, test, msg] of COPY_RULES) {
        if (test(str)) add(rule, file, node, sf, msg);
      }
    }
    // exported component names (duplicate rule)
    if (
      (ts.isFunctionDeclaration(node) || ts.isVariableStatement(node)) &&
      node.modifiers?.some((m) => m.kind === ts.SyntaxKind.ExportKeyword)
    ) {
      const names = ts.isFunctionDeclaration(node)
        ? [node.name?.text]
        : node.declarationList.declarations.map((d) => d.name.getText());
      for (const n of names) {
        if (
          n &&
          /^[A-Z][A-Za-z0-9]+$/.test(n) &&
          !DUP_IGNORE.has(n) &&
          rel.startsWith("src/components/")
        ) {
          const list = exportsSeen.get(n) ?? [];
          list.push(rel);
          exportsSeen.set(n, list);
        }
      }
    }
    ts.forEachChild(node, walk);
  };
  walk(sf);
}

for (const [name, list] of exportsSeen) {
  const uniq = [...new Set(list)];
  if (uniq.length > 1) {
    findings.push({
      rule: "duplicate",
      where: uniq.join(", "),
      msg: `component ${name} is exported from ${uniq.length} files`,
    });
  }
}

/** The icon library is imported in one place: src/components/icons. */
const ICON_LIB = /^(?:@phosphor-icons\/react|lucide-react)(?:\/|$)/;
const ICON_HOME = "src/components/icons/";
const sourceFiles = [];
const walkSources = (dir) => {
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isDirectory()) {
      if (e.name === "node_modules" || e.name === ".next") continue;
      walkSources(p);
    } else if (/\.(tsx?|mjs|cjs|js)$/.test(e.name)) {
      sourceFiles.push(p);
    }
  }
};
for (const dir of ["src", "e2e", "scripts", "tools"]) {
  if (existsSync(join(ROOT, dir))) walkSources(join(ROOT, dir));
}
for (const file of sourceFiles) {
  const rel = relative(ROOT, file).split(sep).join("/");
  if (rel.startsWith(ICON_HOME)) continue;
  const sf = ts.createSourceFile(
    file,
    readFileSync(file, "utf8"),
    ts.ScriptTarget.Latest,
    true,
    /x$/.test(file) ? ts.ScriptKind.TSX : ts.ScriptKind.TS,
  );
  const visit = (node) => {
    let spec = null;
    if (
      (ts.isImportDeclaration(node) || ts.isExportDeclaration(node)) &&
      node.moduleSpecifier
    ) {
      spec = node.moduleSpecifier;
    } else if (
      ts.isCallExpression(node) &&
      (node.expression.kind === ts.SyntaxKind.ImportKeyword ||
        (ts.isIdentifier(node.expression) &&
          node.expression.text === "require")) &&
      node.arguments[0]
    ) {
      spec = node.arguments[0];
    }
    if (spec && ts.isStringLiteralLike(spec) && ICON_LIB.test(spec.text)) {
      add(
        "icon-library",
        file,
        node,
        sf,
        `${spec.text} imported outside ${ICON_HOME}; import icons from "@/components/icons"`,
      );
    }
    ts.forEachChild(node, visit);
  };
  visit(sf);
}

const rules = [
  "raw-element",
  "off-token",
  "mixed-input",
  "two-primaries",
  "stacked-buttons",
  "button-size",
  "lookalike",
  "duplicate",
  "icon-library",
  "folded-copy",
  ...COPY_RULES.map((r) => r[0]),
];
console.log(
  `check:ui-standard — read ${files.length} files, ${sourceFiles.length} sources for imports`,
);
for (const r of rules) {
  console.log(`  ${r}: ${findings.filter((f) => f.rule === r).length}`);
}
if (findings.length > 0) {
  for (const f of findings.slice(0, 5000))
    console.error(`${f.rule}  ${f.where}  ${f.msg}`);
  if (findings.length > 5000) console.error(`… ${findings.length - 5000} more`);
  process.exit(3);
}
console.log("check:ui-standard — clean");
