// @vitest-environment node
// Interface chrome is Title Case: every button and call to action reads
// "Get Measured", never "Get measured"; articles, coordinating conjunctions
// and prepositions stay lowercase unless first or last. Body copy,
// placeholders, validation and empty-state titles stay sentence case: the
// second scan below reads every plain title of an EmptyState, ErrorState and
// the other state parts and fails on a Title Case one ("Select a
// Notification" passed until 8 Dec 2026). Until 7 Dec 2026 only StatusPill and the Orders copy had a
// case test, so a label written straight into a prop ("Get measured" on the
// Vault empty state) or between <Button> tags passed; this scan reads every
// such label in src. A sheet's or dialog's title is chrome too: "Post
// options" and "Share this outfit" passed until the scan read them.
import { readdirSync, readFileSync } from "node:fs";
import { join, relative } from "node:path";
import { describe, expect, it } from "vitest";

const SRC = join(__dirname, "..");

const MINOR = new Set(
  (
    "a an the and but or nor for so yet as at by in of off on per to up via " +
    "with from into onto over than upon about above across after along among " +
    "around before behind below beneath beside between beyond down during " +
    "except inside like near outside past since through toward towards under " +
    "until within without"
  ).split(" "),
);

/** Props and keys whose string value is a control's visible label. */
const LABEL_PROPS =
  "ctaLabel|retryLabel|confirmLabel|submitLabel|actionLabel|primaryLabel|secondaryLabel|buttonLabel|cancelLabel|cta|cta2";
/** A menu item's label is chrome too. */
const MENU_LABEL = /<MenuItem\b[^>]*?\blabel="([^"{}]+)"/g;
/** So is a switch's: the toggle names a setting ("Allow Comments"). */
const SWITCH_LABEL = /<Switch\b[^<]{0,400}?\baria-label="([^"{}]+)"/g;
const PROP_VALUE = new RegExp(
  `\\b(?:${LABEL_PROPS})\\s*[=:]\\s*\\{?\\s*(["'\`])([^"'\`{}$]+)\\1`,
  "g",
);
/** Labels a status line reads as a sentence, with the reason. */
const SENTENCES = new Set([
  // status lines on failed media and bubbles, read as sentences
  "Failed — tap to retry",
  "Tap to retry",
  // the caption's inline "… more", part of the caption text
  "more",
]);

/** A label held in state for a control ("Start Sign-In Again" on a retry). */
const STATE_LABEL =
  /(?:\[\s*\w*[lL]abel\s*,\s*\w+\s*\]\s*=\s*useState(?:<[^>]*>)?\(|\bset\w*Label\()\s*(["'`])([^"'`{}$]+)\1/g;
/** A link drawn as a button: the button heights and corner radii. */
const BUTTON_SHAPE = /\b(?:h-(?:9|10|11|12)|rounded-(?:card|pill))\b/;

/**
 * Plain text between <Button …> or <button …> and its closing tag, and
 * between <Link …> or <a …> when the link is drawn as a button. The opening
 * tag is read brace by brace, so `onClick={() => …}` does not end it.
 */
function controlTexts(text: string): { label: string; index: number }[] {
  const out: { label: string; index: number }[] = [];
  const open = /<(Button|button|Link|a)\b/g;
  for (let m = open.exec(text); m; m = open.exec(text)) {
    let i = m.index + m[0].length;
    let depth = 0;
    let quote = "";
    for (; i < text.length; i++) {
      const c = text[i]!;
      if (quote) {
        if (c === quote) quote = "";
      } else if (c === '"' || c === "'" || c === "`") quote = c;
      else if (c === "{") depth++;
      else if (c === "}") depth--;
      else if (c === ">" && depth === 0) break;
    }
    if (text[i - 1] === "/") continue; // self-closing
    const tag = m[1]!;
    if (
      (tag === "Link" || tag === "a") &&
      !BUTTON_SHAPE.test(text.slice(m.index, i))
    ) {
      continue; // a link inside prose keeps its sentence
    }
    const rest = text.slice(i + 1);
    const close = rest.match(new RegExp(`^([^<{}]*?)</${tag}>`));
    if (!close) continue;
    const label = close[1]!.replace(/\s+/g, " ").trim();
    if (/[A-Za-z]/.test(label)) out.push({ label, index: m.index });
  }
  return out;
}

/** The opening tag that starts at `index`, read brace by brace. */
function openingTag(text: string, index: number): string {
  let depth = 0;
  let quote = "";
  let i = index;
  for (; i < text.length; i++) {
    const c = text[i]!;
    if (quote) {
      if (c === quote) quote = "";
    } else if (c === '"' || c === "'" || c === "`") quote = c;
    else if (c === "{") depth++;
    else if (c === "}") depth--;
    else if (c === ">" && depth === 0) break;
  }
  return text.slice(index, i);
}

/** The plain `title="…"` of every <Sheet> and <Dialog> (their header): chrome, as "Post Options" and "Report Post" are. */
function sheetTitles(text: string): { label: string; index: number }[] {
  const out: { label: string; index: number }[] = [];
  const open = /<(Sheet|Dialog)\b/g;
  for (let m = open.exec(text); m; m = open.exec(text)) {
    const title = openingTag(text, m.index).match(/\btitle=(["'])([^"'{}]+)\1/);
    if (title) out.push({ label: title[2]!.trim(), index: m.index });
  }
  return out;
}

/** The words of a label that break Title Case. */
function caseFaults(label: string): string[] {
  const words = label
    .replace(/[“”"()]/g, " ")
    .split(/\s+/)
    .filter(Boolean);
  const faults: string[] = [];
  words.forEach((word, i) => {
    const bare = word.replace(/[.,:;!?…]+$/, "");
    if (!/^[a-z]/.test(bare)) return; // capitalised, symbol, number, @handle
    if (/[A-Z]/.test(bare) || /[./@]/.test(bare)) return; // iOS, apparule.com
    const head = bare.split(/[-’']/)[0]!;
    const edge = i === 0 || i === words.length - 1;
    if (!edge && MINOR.has(head)) return;
    faults.push(bare);
  });
  return faults;
}

/** A source with its catalog lookups read as the English they ask for. */
function plain(text: string): string {
  return text
    .replace(/=\{t\("([^"\\]*)"\)\}/g, '="$1"')
    .replace(/\{t\("([^"\\]*)"\)\}/g, "$1");
}

function sources(dir: string): string[] {
  const out: string[] = [];
  for (const entry of readdirSync(dir, { withFileTypes: true })) {
    const path = join(dir, entry.name);
    if (entry.isDirectory()) {
      // generated code, mock data and the dev-only component gallery
      if (!["generated", "mocks", "dev"].includes(entry.name)) {
        out.push(...sources(path));
      }
    } else if (/\.tsx?$/.test(entry.name) && !/\.test\./.test(entry.name)) {
      out.push(path);
    }
  }
  return out;
}

/** Every control label in a source text, with its line. */
function labelsIn(text: string): { label: string; line: number }[] {
  const found: { label: string; line: number }[] = [];
  const lineOf = (index: number) => text.slice(0, index).split("\n").length;
  for (const m of text.matchAll(PROP_VALUE)) {
    found.push({ label: m[2]!.trim(), line: lineOf(m.index!) });
  }
  for (const m of text.matchAll(STATE_LABEL)) {
    found.push({ label: m[2]!.trim(), line: lineOf(m.index!) });
  }
  for (const m of text.matchAll(MENU_LABEL)) {
    found.push({ label: m[1]!.trim(), line: lineOf(m.index!) });
  }
  for (const m of text.matchAll(SWITCH_LABEL)) {
    found.push({ label: m[1]!.trim(), line: lineOf(m.index!) });
  }
  for (const c of controlTexts(text)) {
    found.push({ label: c.label, line: lineOf(c.index) });
  }
  for (const t of sheetTitles(text)) {
    found.push({ label: t.label, line: lineOf(t.index) });
  }
  return found.filter(
    (l) => !SENTENCES.has(l.label) && !/^[a-z]+(?:_[a-z]+)+$/.test(l.label),
  );
}

describe("control labels are Title Case", () => {
  const files = sources(SRC);
  const labels = files.flatMap((file) =>
    labelsIn(plain(readFileSync(file, "utf8"))).map((l) => ({
      ...l,
      file: relative(SRC, file),
    })),
  );

  it("reads the sources and their labels", () => {
    expect(files.length).toBeGreaterThan(300);
    expect(labels.length).toBeGreaterThan(150);
  });

  it("no button or call to action is sentence case", () => {
    const faults = labels
      .map((l) => ({ ...l, words: caseFaults(l.label) }))
      .filter((l) => l.words.length > 0)
      .map((l) => `${l.file}:${l.line}: "${l.label}" (${l.words.join(", ")})`);
    expect(faults).toEqual([]);
  });

  it("the scan catches a sentence-case label and passes a Title Case one", () => {
    const probe = [
      '<EmptyState context="vault" ctaLabel="Get measured" />',
      '{ cta: "Back to feed" }',
      '<Button kind="secondary">\n  Go to vault\n</Button>',
      "<button type='button'>Try again</button>",
      "<Button onClick={() => go(1)} kind={a > b ? 'x' : 'y'}>Save to vault</Button>",
      '<MenuItem label="Copy link" onSelect={copy} />',
      'const [retryLabel, setRetryLabel] = useState("Start sign-in again");',
      'setRetryLabel("Retry completion");',
      '<Link href="/" className="inline-flex h-11 rounded-card">Back home</Link>',
      '<a href="/terms" className="underline">read the terms</a>',
      '<Sheet\n  open={open}\n  onOpenChange={(o) => set(o)}\n  title="Post options"\n>',
      '<Switch\n  checked={on}\n  onCheckedChange={(v) => set(v)}\n  aria-label="Allow comments"\n/>',
    ].join("\n");
    const found = labelsIn(probe).map((l) => l.label);
    expect(found).toEqual([
      "Get measured",
      "Back to feed",
      "Start sign-in again",
      "Retry completion",
      "Copy link",
      "Allow comments",
      "Go to vault",
      "Try again",
      "Save to vault",
      "Back home",
      "Post options",
    ]);
    expect(found.every((l) => caseFaults(l).length > 0)).toBe(true);
    for (const good of [
      "Get Measured",
      "Back to Feed",
      "Request an Outfit",
      "Pay ₦45,000",
      "Sign In with Apple",
      "Open on apparule.com",
      "Message @amara.designs",
    ]) {
      expect(caseFaults(good)).toEqual([]);
    }
  });
});

/** The state parts whose title is an empty-state or error title. */
const STATE_PARTS =
  /<(EmptyState|ErrorState|StateBlock|StateMessage|AdsStateMessage|CreatorState|CapabilityState)\b/g;
/** Names that keep their capital inside a sentence. */
const PROPER = new Set([
  "Apparule",
  "Discover",
  "Reels",
  "Reel",
  "Live",
  "Google",
  "Apple",
  "iOS",
  "Android",
  "I",
]);

/** The plain `title="…"` of every state part, with its line. */
function stateTitles(text: string): { label: string; line: number }[] {
  const out: { label: string; line: number }[] = [];
  const lineOf = (index: number) => text.slice(0, index).split("\n").length;
  for (const m of text.matchAll(STATE_PARTS)) {
    const tag = openingTag(text, m.index!);
    const title = tag.match(/\btitle=(?:\{\s*)?(["'])([^"'{}]+)\1/);
    // a template title reads with each placeholder as one word
    const template = tag.match(/\btitle=\{\s*`([^`]*)`\s*\}/);
    const label = title
      ? title[2]!
      : template
        ? template[1]!.replace(/\$\{[^}]*\}/g, "x")
        : null;
    if (label) out.push({ label: label.trim(), line: lineOf(m.index!) });
  }
  return out;
}

/** The words after the first that a sentence would not capitalise. */
function sentenceFaults(label: string): string[] {
  return label
    .replace(/[“”"()]/g, " ")
    .split(/\s+/)
    .filter(Boolean)
    .slice(1)
    .map((w) => w.replace(/[.,:;!?…]+$/, ""))
    .filter(
      (w) =>
        /^[A-Z][a-z]/.test(w) &&
        !PROPER.has(w) &&
        !PROPER.has(w.replace(/[’']s$/, "")),
    );
}

describe("empty-state and error titles are sentence case", () => {
  const titles = sources(SRC).flatMap((file) =>
    stateTitles(plain(readFileSync(file, "utf8"))).map((t) => ({
      ...t,
      file: relative(SRC, file),
    })),
  );

  it("reads the state titles", () => {
    expect(titles.length).toBeGreaterThan(40);
  });

  it("a state title is one short line, never a sentence with a full stop", () => {
    // the body line carries the sentence ("No events match this filter" over
    // "Try another city or week.")
    const faults = titles
      .filter((t) => /\.\s*$/.test(t.label) && !/…$/.test(t.label))
      .map((t) => `${t.file}:${t.line}: "${t.label}"`);
    expect(faults).toEqual([]);
  });

  it("no state title is Title Case", () => {
    // The app's own ARB copy, carried to the web as written.
    const APP_COPY = new Set([
      "Designers Only",
      "No Clients Found",
      "No Clients Yet",
    ]);
    const faults = titles
      .filter((t) => !APP_COPY.has(t.label))
      .map((t) => ({ ...t, words: sentenceFaults(t.label) }))
      .filter((t) => t.words.length > 0)
      .map((t) => `${t.file}:${t.line}: "${t.label}" (${t.words.join(", ")})`);
    expect(faults).toEqual([]);
  });

  it("the scan catches a Title Case state title and passes a sentence", () => {
    const probe = [
      '<EmptyState\n  context="notifications"\n  title="Select a Notification"\n  line="x"\n/>',
      '<ErrorState title="Couldn’t Load Events" onRetry={retry} />',
      '<EmptyState context="reels" title="No Reels yet" />',
      '<EmptyState\n  context="explore"\n  title={`No looks match “${q}”`}\n/>',
    ].join("\n");
    const found = stateTitles(probe).map((t) => t.label);
    expect(found).toEqual([
      "Select a Notification",
      "Couldn’t Load Events",
      "No Reels yet",
      "No looks match “x”",
    ]);
    expect(found.map((l) => sentenceFaults(l))).toEqual([
      ["Notification"],
      ["Load", "Events"],
      [],
      [],
    ]);
  });
});
