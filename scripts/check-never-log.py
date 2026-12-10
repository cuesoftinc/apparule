#!/usr/bin/env python3
"""Fails (exit 3) when a Go, Python or TypeScript log call passes a field the never-log list names.

The list (docs/engineering.md section 5) is scripts/never-log.txt: one `category | words` row per field, where a log
argument matches when its name ends in those words (`session_token`, `sessionToken` and `req.Token` all end in "token";
`tokenCount` does not). A name is a variable or field in the call's arguments, a Go slog key, a Python keyword or
`extra` key, a TypeScript object key, or a string key read from a header or map. The message string itself is never read;
only its f-string and template interpolations are.

A finding the code needs to keep is listed in scripts/never-log-allowlist.txt as `path | name | reason`; an entry that
matches nothing fails too, so the allowlist cannot outlive its line. Prints the files and log calls it read; reading none
fails. Exit 3 when findings or stale entries exist, 1 when the check could not run. `--self-test` plants a line in each
language and requires the check to catch it.
"""

import argparse
import os
import re
import sys
import tempfile
from dataclasses import dataclass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SCAN_DIRS = ["api", "web/src"]
LANGUAGES = {".go": "go", ".py": "python", ".ts": "ts", ".tsx": "ts", ".mjs": "ts", ".js": "ts"}
SKIP_DIRS = {
    "node_modules", "dist", "build", ".next", ".venv", "venv", "__pycache__", "tests", "tests_body3d", "testdata",
    "fixtures", "e2e", "mocks", "mock", "dev-assets", "generated", ".git",
}
SKIP_FILE = re.compile(r"(_test\.go|\.test\.[tj]sx?|\.spec\.[tj]sx?|(^|/)test_[^/]*\.py|_pb2\.py|\.d\.ts)$")

# What a call's receiver is called, and which of its methods write a log line or carry fields into later ones.
RECEIVERS = {"slog", "log", "logger", "logging", "console", "lg", "logs", "_log", "_logger"}
METHODS = {
    "go": {"Debug", "Info", "Warn", "Error", "DebugContext", "InfoContext", "WarnContext", "ErrorContext", "Log",
            "LogAttrs", "With", "Print", "Printf", "Println", "Fatal", "Fatalf", "Fatalln", "Panic", "Panicf"},
    "python": {"debug", "info", "warning", "warn", "error", "exception", "critical", "log", "bind", "new"},
    "ts": {"debug", "info", "warn", "error", "log", "trace", "fatal", "child"},
}
GO_ATTR = re.compile(r"\bslog\.(String|Int|Int64|Uint64|Bool|Float64|Duration|Time|Any|Group)\s*\(\s*\"([^\"]*)\"")
NESTED_KEY = re.compile(
    r"\[\s*[\"']([A-Za-z_][\w.\-]*)[\"']\s*\]|\.(?:get|Get|getenv|Getenv|pop|Header)\(\s*[\"']([A-Za-z_][\w.\-]*)[\"']"
    r"|[\"']([A-Za-z_][\w.\-]*)[\"']\s*:"
)
COUNT = re.compile(r"\blen\s*\((?:[^()]|\([^()]*\))*\)|\.length\b|\.size\(\)")
IDENT_PATH = re.compile(r"[A-Za-z_][A-Za-z0-9_]*(?:\s*\.\s*[A-Za-z_][A-Za-z0-9_]*)*")
WORD = re.compile(r"[A-Z]+(?![a-z])|[A-Z]?[a-z]+|[0-9]+")


@dataclass
class Finding:
    path: str
    line: int
    name: str
    category: str
    call: str


def load_list(path):
    """Rows of `category | words`; returns [(category, (word, ...))]."""
    rows = []
    with open(path, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            text = raw.split("#", 1)[0].strip()
            if not text:
                continue
            if "|" not in text:
                raise ValueError(f"{path}:{number}: expected `category | words`")
            category, words = (part.strip() for part in text.split("|", 1))
            parts = tuple(w.lower() for w in re.split(r"[\s_]+", words) if w)
            if not category or not parts:
                raise ValueError(f"{path}:{number}: empty category or words")
            rows.append((category, parts))
    if not rows:
        raise ValueError(f"{path}: no fields listed")
    return rows


def load_allowlist(path):
    """Rows of `path | name | reason`; returns {(path, name): reason}."""
    entries = {}
    if not os.path.exists(path):
        return entries
    with open(path, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            text = raw.strip()
            if not text or text.startswith("#"):
                continue
            parts = [part.strip() for part in text.split("|", 2)]
            if len(parts) != 3 or not all(parts):
                raise ValueError(f"{path}:{number}: expected `path | name | reason`")
            entries[(parts[0], parts[1].lower())] = parts[2]
    return entries


def words_of(name):
    out = []
    for piece in re.split(r"[^A-Za-z0-9]+", name):
        out += [w.lower() for w in WORD.findall(piece)]
    return out


def classify(name, fields):
    """The category of the first listed field the name ends in, or None."""
    words = words_of(name)
    if not words:
        return None
    for category, field in fields:
        if len(words) >= len(field) and tuple(words[-len(field):]) == field:
            return category
        # A plural of the last word: `tokens`, `measurements`.
        if words[-1].endswith("s") and len(words) >= len(field):
            plural = tuple(words[-len(field):-1]) + (words[-1][:-1],)
            if plural == field:
                return category
    return None


def mask(text, language):
    """A copy of the text where comments are blanks and string contents are underscores, newlines kept.

    Returns the copy and the string literals as (start, end, value, kind) over the original offsets.
    """
    out = list(text)
    strings = []
    i, n = 0, len(text)

    def blank(a, b, fill=" "):
        for k in range(a, b):
            if out[k] != "\n":
                out[k] = fill

    while i < n:
        c = text[i]
        two = text[i:i + 2]
        if language == "python":
            if c == "#":
                j = text.find("\n", i)
                j = n if j < 0 else j
                blank(i, j)
                i = j
                continue
            m = re.match(r"([rRbBuUfF]{0,2})('''|\"\"\"|'|\")", text[i:])
            if m and (i == 0 or not (text[i - 1].isalnum() or text[i - 1] == "_")):
                prefix, quote = m.group(1), m.group(2)
                start = i + len(prefix)
                j = start + len(quote)
                raw = "r" in prefix.lower()
                while j < n:
                    if text[j] == "\\" and not raw:
                        j += 2
                        continue
                    if text.startswith(quote, j):
                        break
                    j += 1
                strings.append((start, j + len(quote), text[start + len(quote):j], "f" if "f" in prefix.lower() else "s"))
                blank(start + len(quote), j, "_")
                i = j + len(quote)
                continue
            i += 1
            continue
        if two == "//":
            j = text.find("\n", i)
            j = n if j < 0 else j
            blank(i, j)
            i = j
            continue
        if two == "/*":
            j = text.find("*/", i + 2)
            j = n if j < 0 else j + 2
            blank(i, j)
            i = j
            continue
        if c in "\"'`":
            if language == "go" and c == "'":
                j = i + 1
                while j < n and text[j] != "'":
                    j += 2 if text[j] == "\\" else 1
                blank(i + 1, j, "_")
                i = j + 1
                continue
            j = i + 1
            depth = 0
            while j < n:
                if text[j] == "\\" and not (language == "go" and c == "`"):
                    j += 2
                    continue
                if language == "ts" and c == "`":
                    if text.startswith("${", j):
                        depth += 1
                        j += 2
                        continue
                    if depth and text[j] == "}":
                        depth -= 1
                        j += 1
                        continue
                if text[j] == c and not depth:
                    break
                j += 1
            strings.append((i, j + 1, text[i + 1:j], "t" if (language == "ts" and c == "`") else "s"))
            blank(i + 1, j, "_")
            i = j + 1
            continue
        i += 1
    return "".join(out), strings


def split_args(masked, start, end):
    """Top-level argument spans between a call's parentheses, as (a, b) offsets."""
    spans, depth, a = [], 0, start
    for k in range(start, end):
        c = masked[k]
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c == "," and depth == 0:
            spans.append((a, k))
            a = k + 1
    spans.append((a, end))
    return [(x, y) for x, y in spans if masked[x:y].strip()]


def interpolations(value, kind):
    """The expressions inside an f-string or a template literal."""
    if kind == "f":
        return re.findall(r"\{([^{}]+)\}", value)
    if kind == "t":
        return re.findall(r"\$\{([^{}]+)\}", value)
    return []


def names_in(arg_masked, arg_text, strings_in_arg, language, is_message):
    """Every name an argument carries, as (name, how)."""
    found = []
    # A count says how many, never what: len(x) and x.length carry no value.
    arg_masked = COUNT.sub(" ", arg_masked)
    arg_text = COUNT.sub(" ", arg_text)
    if is_message:
        for _, _, value, kind in strings_in_arg:
            for expr in interpolations(value, kind):
                found += [(p, "interpolation") for p in IDENT_PATH.findall(expr)]
        return found
    for path in IDENT_PATH.findall(arg_masked):
        found.append((re.sub(r"\s+", "", path), "argument"))
    for m in NESTED_KEY.finditer(arg_text):
        key = next(g for g in m.groups() if g)
        found.append((key, "key"))
    for m in GO_ATTR.finditer(arg_text):
        found.append((m.group(2), "key"))
    for _, _, value, kind in strings_in_arg:
        for expr in interpolations(value, kind):
            found += [(p, "interpolation") for p in IDENT_PATH.findall(expr)]
    return found


def scan_text(relpath, text, language, fields):
    masked, strings = mask(text, language)
    methods = METHODS[language]
    findings, calls = [], 0
    call_re = re.compile(r"((?:[A-Za-z_]\w*\s*\.\s*)*)([A-Za-z_]\w*)\s*\.\s*([A-Za-z_]\w*)\s*\(")
    for m in call_re.finditer(masked):
        receiver, method = m.group(2), m.group(3)
        if receiver.lower() not in RECEIVERS or method not in methods:
            continue
        open_at = m.end() - 1
        depth, k = 0, open_at
        while k < len(masked):
            if masked[k] in "([{":
                depth += 1
            elif masked[k] in ")]}":
                depth -= 1
                if depth == 0:
                    break
            k += 1
        if depth != 0:
            continue
        calls += 1
        line = text.count("\n", 0, m.start(2)) + 1
        args = split_args(masked, open_at + 1, k)
        message_seen = False
        paired = language == "go" and not method.startswith(("Print", "Fatal", "Panic"))
        position = 0
        for a, b in args:
            piece_masked, piece_text = masked[a:b], text[a:b]
            inside = [s for s in strings if a <= s[0] and s[1] <= b]
            stripped = piece_masked.strip()
            whole_string = len(inside) == 1 and re.fullmatch(r"[rRbBuUfF]{0,2}(?:'''|\"\"\"|'|\"|`)_*(?:'''|\"\"\"|'|\"|`)", stripped)
            if whole_string and not message_seen:
                message_seen = True
                for name, how in names_in(piece_masked, piece_text, inside, language, True):
                    category = classify(name, fields)
                    if category:
                        findings.append(Finding(relpath, line, name, category, f"{receiver}.{method}"))
                continue
            if message_seen:
                position += 1
            if whole_string:
                # slog's arguments after the message alternate key and value; only a key names a field.
                value = inside[0][2]
                if paired and position % 2 == 1 and re.fullmatch(r"[A-Za-z_][\w.\-]*", value):
                    category = classify(value, fields)
                    if category:
                        findings.append(Finding(relpath, line, value, category, f"{receiver}.{method}"))
                continue
            if paired and GO_ATTR.match(piece_text.strip()):
                position = 0
            for name, how in names_in(piece_masked, piece_text, inside, language, False):
                category = classify(name, fields)
                if category:
                    findings.append(Finding(relpath, line, name, category, f"{receiver}.{method}"))
    return findings, calls


def candidate_files(root, dirs):
    for top in dirs:
        base = os.path.join(root, top)
        for current, names, files in os.walk(base):
            names[:] = sorted(d for d in names if d not in SKIP_DIRS)
            for file in sorted(files):
                relpath = os.path.relpath(os.path.join(current, file), root).replace(os.sep, "/")
                if SKIP_FILE.search(relpath):
                    continue
                language = LANGUAGES.get(os.path.splitext(file)[1])
                if language:
                    yield relpath, language


def run(root, dirs, list_path, allowlist_path, out=sys.stdout):
    fields = load_list(list_path)
    allow = load_allowlist(allowlist_path)
    files, calls = {"go": 0, "python": 0, "ts": 0}, {"go": 0, "python": 0, "ts": 0}
    findings, used = [], set()
    for relpath, language in candidate_files(root, dirs):
        with open(os.path.join(root, relpath), encoding="utf-8", errors="replace") as handle:
            text = handle.read()
        files[language] += 1
        found, n = scan_text(relpath, text, language, fields)
        calls[language] += n
        for f in found:
            key = (f.path, f.name.lower())
            if key in allow:
                used.add(key)
            else:
                findings.append(f)
    stale = sorted(set(allow) - used)
    for f in findings:
        print(f"{f.path}:{f.line}: {f.call} logs `{f.name}` ({f.category})", file=out)
    for path, name in stale:
        print(f"{allowlist_path}: `{path} | {name}` matches no log call", file=out)
    print(
        "never-log: scanned " + ", ".join(f"{files[x]} {x} files ({calls[x]} log calls)" for x in files)
        + f"; {len(findings)} findings, {len(stale)} stale allowlist entries",
        file=out,
    )
    if not all(files.values()) or not all(calls.values()):
        print("never-log: read no file or no log call in a language; the check cannot vouch for it", file=sys.stderr)
        return 1
    return 3 if findings or stale else 0


PLANTED = {
    "api/svc/a.go": (
        'package a\nimport "log/slog"\nfunc f(email string, t Token) {\n\tslog.Info("signed in", "step", "x")\n'
        '\tslog.Warn("bad", "session_token", t.Value)\n}\n',
        'slog.Warn("bad", "session_token"',
    ),
    "api/svc/b.py": (
        'import logging\nlog = logging.getLogger("x")\n\n\ndef f(user):\n    log.info("signed in", extra={"step": "x"})\n'
        '    log.warning("bad %s", user.email)\n',
        'log.warning("bad %s", user.email)',
    ),
    "web/src/c.ts": (
        'export function f(req: Req) {\n  console.info({ step: "x" });\n  console.error("bad", { refreshToken: req.refreshToken });\n}\n',
        'console.error("bad", { refreshToken',
    ),
}
CLEAN = {
    "api/svc/clean.go": 'package a\nimport "log/slog"\nfunc f(tokenCount int, err error) {\n\tslog.Warn("token rejected", "token_type", "bearer", "count", tokenCount, "error", err)\n}\n',
    "api/svc/clean.py": 'import logging\nlog = logging.getLogger("x")\n\n\ndef f(n):\n    log.info("session token expired for %s accounts", n)\n    # log.warning("x", email)\n',
    "web/src/clean.ts": 'export function f(n: number) {\n  console.info("email sent", { count: n });\n  // console.error(email)\n}\n',
}
SELF_LIST = "credential | token\nidentity | email\n"


def self_test():
    failures = []
    with tempfile.TemporaryDirectory() as root:
        def write(rel, text):
            path = os.path.join(root, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(text)

        list_path = os.path.join(root, "list.txt")
        allow_path = os.path.join(root, "allow.txt")
        write("list.txt", SELF_LIST)
        write("allow.txt", "")
        for rel, text in CLEAN.items():
            write(rel, text)

        class Sink:
            def __init__(self):
                self.text = ""

            def write(self, value):
                self.text += value

        def go(allow=""):
            write("allow.txt", allow)
            sink = Sink()
            return run(root, ["api", "web/src"], list_path, allow_path, sink), sink.text

        # Planted files carry a third-party-free line the check must name; a clean tree must pass.
        # The clean tree needs a log call in every language, so each clean file has one.
        code, text = go()
        if code != 0:
            failures.append(f"clean tree did not pass (exit {code}): {text.strip()}")
        for rel, (body, marker) in PLANTED.items():
            write(rel, body)
            code, text = go()
            if code != 3 or rel not in text:
                failures.append(f"planted line in {rel} not caught (exit {code}): {text.strip()}")
            os.remove(os.path.join(root, rel))
        for rel, (body, marker) in PLANTED.items():
            write(rel, body)
        code, text = go()
        if code != 3 or not all(rel in text for rel in PLANTED):
            failures.append(f"each of the three planted files should give a finding (exit {code}): {text.strip()}")
        allow_all = (
            "api/svc/a.go | session_token | self-test\napi/svc/b.py | user.email | self-test\n"
            "web/src/c.ts | refreshToken | self-test\nweb/src/c.ts | req.refreshToken | self-test\n"
        )
        code, text = go(allow_all)
        if code != 0:
            failures.append(f"an allowlisted line still failed (exit {code}): {text.strip()}")
        code, text = go(allow_all + "api/svc/gone.go | token | self-test\n")
        if code != 3 or "matches no log call" not in text:
            failures.append(f"a stale allowlist entry passed (exit {code}): {text.strip()}")
        for rel in PLANTED:
            os.remove(os.path.join(root, rel))
        for rel in CLEAN:
            os.remove(os.path.join(root, rel))
        code, text = go()
        if code != 1:
            failures.append(f"an empty tree must exit 1, got {code}")
    for failure in failures:
        print(f"never-log self-test: {failure}", file=sys.stderr)
    if failures:
        return 3
    print("never-log self-test: the planted lines in Go, Python and TypeScript were caught; clean lines, the allowlist and an empty tree behave")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--root", default=ROOT)
    parser.add_argument("--list", default=os.path.join(ROOT, "scripts", "never-log.txt"))
    parser.add_argument("--allowlist", default=os.path.join(ROOT, "scripts", "never-log-allowlist.txt"))
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("dirs", nargs="*", default=SCAN_DIRS)
    args = parser.parse_args()
    try:
        if args.self_test:
            return self_test()
        return run(args.root, args.dirs, args.list, args.allowlist)
    except (OSError, ValueError) as error:
        print(f"never-log: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
