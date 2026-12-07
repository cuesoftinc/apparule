#!/usr/bin/env python3
"""Fails (exit 3) when a script hands a bearer token, password or key to a command as an argument.

Arguments show in every process listing on the machine; a secret travels on stdin (curl --config -, --password-stdin),
in the environment, or in a file instead. Reads the tracked shell scripts, Makefiles and workflow run blocks, or the
files given. Exit 1 means the check could not read its input.
"""

import os
import re
import shlex
import subprocess
import sys

SECRET_NAME = re.compile(
    r"(?i)(^|_)(TOKEN|PASSWORD|PASSWD|PASS|SECRET|API_?KEY|APP_?KEY|PRIVATE_KEY|P8|CREDENTIALS?|DATABASE_URL|DB_URL|DSN)($|_)"
)
NOT_SECRET_SUFFIX = re.compile(r"(?i)_(PATH|FILE|ID|NAME|URL|ENDPOINT|SCOPE|TYPE|ALIAS)$")
VAR_REF = re.compile(r"\$\{?!?#?([A-Za-z_][A-Za-z0-9_]*)")
HEADER = re.compile(
    r"(?i)(^|\s)(authorization|proxy-authorization|cookie|[a-z0-9-]*(api|app|auth)-?key|[a-z0-9-]*token)\s*:\s*\S"
)
BEARER = re.compile(r"(?i)\bbearer\s+(\$|%s|__CMDSUB|[A-Za-z0-9._~+/=-]{16,})")
URL_PASSWORD = re.compile(r"[a-z][a-z0-9+.-]*://[^\s/:@?]+:[^\s/@?]+@")
SECRET_OPTION = re.compile(
    r"(?i)^--?(password|passwd|pass|token|api-?key|app-?key|secret|client-secret|access-token|auth-token|oauth2-bearer|private-key)(=(.*))?$"
)
USER_OPTION = {"-u", "--user", "--proxy-user"}
TOKEN_COMMAND = re.compile(r"print-access-token|print-identity-token|doppler\s+secrets\s+get|find-generic-password")
FUNCTION_DEF = re.compile(r"(?m)^\s*(function\s+)?([A-Za-z_][A-Za-z0-9_-]*)\s*\(\)\s*\{")
PLAIN_VALUE = re.compile(r"^\$\{?[A-Za-z_][A-Za-z0-9_]*\}?$")
SUB_PLAIN = "__CMDSUB__"
SUB_SECRET = "__CMDSUB_SECRET__"

SKIP_PREFIX = {
    "if",
    "then",
    "else",
    "elif",
    "fi",
    "do",
    "done",
    "while",
    "until",
    "!",
    "{",
    "}",
    "time",
    "function",
    "esac",
    "in",
}
WRAPPERS = {"exec", "command", "env", "sudo", "nohup", "nice", "timeout", "xargs", "doppler"}
WHOLE_BUILTINS = {
    ":",
    "[",
    "[[",
    "test",
    "export",
    "local",
    "declare",
    "readonly",
    "typeset",
    "return",
    "read",
    "set",
    "unset",
    "shift",
    "trap",
    "exit",
    "cd",
    "source",
    ".",
    "wait",
    "true",
    "false",
    "let",
    "for",
    "case",
    "select",
    "shopt",
    "pushd",
    "popd",
    "break",
    "continue",
}
PRINTERS = {"printf", "echo"}
SEPARATORS = {"|", "||", "&&", ";", "&", "(", ")", ";;", "|&", "\n"}
OPERATORS = [
    "<<<",
    "<<-",
    "&>>",
    ">>",
    "<<",
    "&&",
    "||",
    ";;",
    "|&",
    ">&",
    "<&",
    "&>",
    ">|",
    "<>",
    "(",
    ")",
    ";",
    "<",
    ">",
    "|",
    "&",
]
REDIRECTS = {">", ">>", "<", ">|", "<>", "&>", ">&", "<&", "&>>"}


TAINTED = set()


def is_secret_name(name):
    if name in TAINTED:
        return True
    upper = name.upper()
    if upper.endswith(("DATABASE_URL", "DB_URL")):
        return True
    if NOT_SECRET_SUFFIX.search(upper):
        return False
    return bool(SECRET_NAME.search(upper))


def secret_reason(word, values_only=False):
    """Why an argument word carries a secret, or None; values_only ignores literal header text."""
    for name in VAR_REF.findall(word):
        if is_secret_name(name):
            return f"expands ${name}"
    if SUB_SECRET in word:
        return "carries a token printed by a command substitution"
    if values_only:
        return None
    if HEADER.search(word) or BEARER.search(word):
        return "carries a credential header"
    if URL_PASSWORD.search(word):
        return "carries a URL with a password"
    return None


def clean(text, makefile=False):
    """Drops comments, heredoc bodies and line continuations; returns [(line number, statement)]."""
    if makefile:
        kept, continued = [], False
        for raw in text.split("\n"):
            if continued or re.match(r"^(override\s+|export\s+)?[A-Za-z_][A-Za-z0-9_.-]*\s*(\?|:|::|\+|!)?=", raw):
                continued = raw.endswith("\\")
                kept.append("")
            else:
                kept.append(raw)
        text = "\n".join(kept)
        text = re.sub(r"(?<!\$)\$\(([A-Za-z_][A-Za-z0-9_]*)\)", r"${\1}", text)
        text = text.replace("$$", "$")
    out, statements = [], []
    stack = [["", 0]]  # each context: quote state, paren depth
    i, line, start, pending_heredocs, word_start = 0, 1, 1, [], True
    n = len(text)
    while i < n:
        c = text[i]
        quote, depth = stack[-1]
        if quote == "'":
            out.append(c)
            if c == "'":
                stack[-1][0] = ""
            if c == "\n":
                line += 1
            i += 1
            continue
        if c == "\\" and i + 1 < n:
            if text[i + 1] == "\n":
                out.append(" ")
                line += 1
                i += 2
                continue
            out.append(text[i : i + 2])
            i += 2
            word_start = False
            continue
        if quote == '"':
            if c == '"':
                stack[-1][0] = ""
            elif text.startswith("$(", i):
                stack.append(["", 0])
                out.append("$(")
                i += 2
                continue
            if c == "\n":
                line += 1
            out.append(c)
            i += 1
            continue
        # unquoted
        if c == "#" and word_start:
            while i < n and text[i] != "\n":
                i += 1
            continue
        if c in "'\"":
            stack[-1][0] = c
            out.append(c)
            word_start = False
            i += 1
            continue
        if text.startswith("$(", i):
            stack.append(["", 0])
            out.append("$(")
            i += 2
            word_start = True
            continue
        if c == "(":
            stack[-1][1] += 1
        elif c == ")":
            if depth > 0:
                stack[-1][1] -= 1
            elif len(stack) > 1:
                stack.pop()
        if text.startswith("<<", i) and not text.startswith("<<<", i):
            m = re.match(r"<<-?\s*(['\"]?)([A-Za-z_][A-Za-z0-9_]*)\1", text[i:])
            if m:
                pending_heredocs.append(m.group(2))
                out.append(text[i : i + m.end()])
                i += m.end()
                continue
        if c == "\n":
            line += 1
            if pending_heredocs:
                for delim in pending_heredocs:
                    while i + 1 < n:
                        end = text.find("\n", i + 1)
                        end = n if end < 0 else end
                        body_line = text[i + 1 : end]
                        i = end
                        line += 1
                        if body_line.strip("\t") == delim:
                            break
                pending_heredocs = []
            if len(stack) == 1 and stack[0][1] == 0:
                statements.append((start, "".join(out)))
                out, start = [], line
            else:
                out.append(" ; ")
            word_start = True
            i += 1
            continue
        out.append(c)
        word_start = c in " \t;|&(){}"
        i += 1
    if stack[0][0] or len(stack) > 1:
        raise ValueError(f"unbalanced quoting or $( from line {start}")
    statements.append((start, "".join(out)))
    return [(ln, s) for ln, s in statements if s.strip()]


def close_paren(text, i):
    """Index of the ) closing the $( that ends just before i, with bash's fresh quoting inside."""
    depth, quote = 0, ""
    while i < len(text):
        c = text[i]
        if quote == "'":
            quote = "" if c == "'" else quote
        elif c == "\\":
            i += 1
        elif quote == '"':
            if c == '"':
                quote = ""
            elif text.startswith("$(", i):
                i = close_paren(text, i + 2)
        elif c in "'\"":
            quote = c
        elif text.startswith("$(", i):
            i = close_paren(text, i + 2)
        elif c == "(":
            depth += 1
        elif c == ")":
            if depth == 0:
                return i
            depth -= 1
        i += 1
    raise ValueError("unclosed $(")


def extract(text, findings, line, path, functions):
    """Replaces each $( ... ) with a placeholder after checking its inside as statements of their own."""
    out, i, quote = [], 0, ""
    while i < len(text):
        c = text[i]
        if quote == "'":
            quote = "" if c == "'" else quote
            out.append(c)
            i += 1
            continue
        if c == "\\" and i + 1 < len(text):
            out.append(text[i : i + 2])
            i += 2
            continue
        if quote == "" and text.startswith("${", i):
            depth, j = 0, i
            while j < len(text):
                if text[j] == "{":
                    depth += 1
                elif text[j] == "}":
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            out.append('"' + text[i : j + 1].replace('"', "") + '"')
            i = j + 1
            continue
        if text.startswith("$((", i):
            end = close_paren(text, i + 2)
            out.append("0")
            i = close_paren(text, end + 1) + 1 if text.startswith(")", end + 1) else end + 1
            continue
        if text.startswith("$(", i):
            end = close_paren(text, i + 2)
            inner = text[i + 2 : end]
            check_statement(inner, findings, line, path, captured=True, functions=functions)
            secret = (
                bool(TOKEN_COMMAND.search(inner))
                or any(is_secret_name(n) for n in VAR_REF.findall(inner))
                or bool(HEADER.search(inner) or BEARER.search(inner))
            )
            out.append(SUB_SECRET if secret else SUB_PLAIN)
            i = end + 1
            continue
        if quote == '"':
            quote = "" if c == '"' else quote
        elif c in "'\"":
            quote = c
        out.append(c)
        i += 1
    return "".join(out)


def tokens(text):
    lexer = shlex.shlex(text, posix=True, punctuation_chars=True)
    lexer.whitespace_split = True
    lexer.commenters = ""
    lexer.wordchars += "$%{}[]!:@,+^"
    result = []
    for tok in lexer:
        if tok and all(ch in "();<>|&" for ch in tok):
            while tok:
                op = next(o for o in OPERATORS if tok.startswith(o))
                result.append(op)
                tok = tok[len(op) :]
        else:
            result.append(tok)
    return result


def segments(toks):
    """Simple commands as (words, separator after) pairs; && and || inside [[ ]] stay in their test."""
    segs, cur, in_test = [], [], False
    for tok in toks:
        if tok == "[[":
            in_test = True
        elif tok == "]]":
            in_test = False
        if tok in SEPARATORS and not (in_test and tok in {"&&", "||", "(", ")"}):
            segs.append((cur, tok))
            cur = []
        else:
            cur.append(tok)
    segs.append((cur, None))
    return [(w, sep) for w, sep in segs if w]


ASSIGNMENT = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)(\[[^]]*\])?\+?=(.*)$", re.DOTALL)


def taint(word):
    """A variable assigned from a secret holds a secret too."""
    m = ASSIGNMENT.match(word)
    if m and secret_reason(m.group(3), values_only=True):
        TAINTED.add(m.group(1))


def check_statement(text, findings, line, path, captured=False, functions=frozenset()):
    text = extract(text, findings, line, path, functions)
    try:
        toks = tokens(text)
    except ValueError as err:
        raise ValueError(f"{path}:{line}: cannot split: {err}") from err
    segs = segments(toks)
    for idx, (words, sep) in enumerate(segs):
        words = list(words)
        while words and words[0] in SKIP_PREFIX:
            words.pop(0)
        while words and ASSIGNMENT.match(words[0]):
            taint(words.pop(0))
        while words and words[0] in WRAPPERS:
            words.pop(0)
            while words and (re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", words[0]) or words[0].startswith("-")):
                words.pop(0)
        if not words:
            continue
        cmd = os.path.basename(words[0])
        if cmd in {"local", "export", "declare", "readonly", "typeset"}:
            for w in words[1:]:
                taint(w)
        if cmd in WHOLE_BUILTINS or cmd.endswith("()"):
            continue
        in_process = cmd in functions
        args, skip_next, redirected_to_file = [], False, False
        for j, w in enumerate(words[1:], start=1):
            if skip_next:
                skip_next = False
                continue
            if w in {"<<<", "<<", "<<-"}:
                skip_next = True
                continue
            if w in REDIRECTS:
                target = words[j + 1] if j + 1 < len(words) else ""
                if w in {">", ">>", ">|", "&>", "&>>"} and not re.match(r"^(&?\d|/dev/std(out|err)|/dev/tty)$", target):
                    redirected_to_file = True
                skip_next = True
                continue
            args.append(w)
        if cmd in PRINTERS and not in_process:
            if cmd == "printf" and args[:1] == ["-v"]:
                continue
            piped = sep in {"|", "|&"} or (captured and idx == len(segs) - 1)
            if piped or redirected_to_file:
                continue
            for w in args:
                why = secret_reason(w, values_only=True)
                if why:
                    findings.append(f"{path}:{line}: {cmd} prints a secret to the output ({why})")
                    break
            continue
        for j, w in enumerate(args):
            if in_process and PLAIN_VALUE.match(w):
                continue
            why = secret_reason(w)
            if why:
                findings.append(f"{path}:{line}: {cmd} argument {why}")
                break
            m = SECRET_OPTION.match(w)
            if m and (m.group(3) or (m.group(2) is None and j + 1 < len(args) and not args[j + 1].startswith("-"))):
                findings.append(f"{path}:{line}: {cmd} takes a secret through {w.split('=')[0]}")
                break
            if w in USER_OPTION and j + 1 < len(args) and ":" in args[j + 1]:
                findings.append(f"{path}:{line}: {cmd} takes a user:password through {w}")
                break


def workflow_runs(text):
    """Shell of each run: step as (line, script); ${{ }} expressions become placeholders or findings."""
    lines = text.split("\n")
    i = 0
    while i < len(lines):
        m = re.match(r"^(\s*)(-\s+)?run:\s*(.*)$", lines[i])
        if not m:
            i += 1
            continue
        indent = len(m.group(1)) + (len(m.group(2)) if m.group(2) else 0)
        rest = m.group(3)
        if rest and rest[0] not in "|>":
            yield i + 1, rest
            i += 1
            continue
        body, start = [], i + 2
        i += 1
        while i < len(lines) and (not lines[i].strip() or len(lines[i]) - len(lines[i].lstrip()) > indent):
            body.append(lines[i])
            i += 1
        yield start, "\n".join(body)


def tracked_files(root):
    out = subprocess.run(["git", "-C", root, "ls-files"], check=True, capture_output=True, text=True).stdout.split("\n")
    picked = []
    for rel in out:
        if not rel or "/node_modules/" in rel:
            continue
        base = os.path.basename(rel)
        if (
            rel.endswith((".sh", ".bash", ".mk"))
            or base == "Makefile"
            or re.match(r"^\.github/workflows/.*\.ya?ml$", rel)
        ):
            picked.append(rel)
        elif re.match(r"^(scripts|tool|\.github/scripts|mobile/flutter/tool)/", rel) and "." not in base:
            try:
                with open(os.path.join(root, rel), encoding="utf-8") as fh:
                    if re.match(r"^#!.*\b(ba|z)?sh\b", fh.readline()):
                        picked.append(rel)
            except (OSError, UnicodeDecodeError):
                pass
    return picked


def check_file(rel, text, findings, functions):
    """Checks one file's statements; returns how many it read."""
    statements = 0
    if re.search(r"\.ya?ml$", rel):
        for line, script in workflow_runs(text):
            for m in re.finditer(r"\$\{\{\s*secrets\.([A-Za-z0-9_]+)\s*\}\}", script):
                findings.append(
                    f"{rel}:{line}: run block puts secrets.{m.group(1)} in the script text; pass it through env:"
                )
            script = re.sub(r"\$\{\{.*?\}\}", "GHEXPR", script)
            for sline, stmt in clean(script):
                statements += 1
                check_statement(stmt, findings, line + sline - 1, rel, functions=functions)
        return statements
    for line, stmt in clean(text, makefile=os.path.basename(rel) == "Makefile" or rel.endswith(".mk")):
        statements += 1
        check_statement(stmt, findings, line, rel, functions=functions)
    return statements


def main(argv):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    files = argv[1:] or tracked_files(root)
    base = os.getcwd() if argv[1:] else root
    findings, checked, statements = [], 0, 0
    texts = {}
    for rel in files:
        try:
            with open(os.path.join(base, rel), encoding="utf-8") as fh:
                texts[rel] = fh.read()
        except OSError as err:
            print(f"cannot read {rel}: {err}", file=sys.stderr)
            return 1
    functions = frozenset(m.group(2) for t in texts.values() for m in FUNCTION_DEF.finditer(t))
    for rel in files:
        text = texts[rel]
        checked += 1
        try:
            TAINTED.clear()
            for _ in range(5):
                before = set(TAINTED)
                check_file(rel, text, [], functions)
                if TAINTED == before:
                    break
            statements += check_file(rel, text, findings, functions)
        except ValueError as err:
            print(f"{rel}: {err}", file=sys.stderr)
            return 1
    for f in findings:
        print(f)
    print(f"checked {statements} statements in {checked} files, {len(findings)} pass a secret as an argument")
    if checked == 0 or statements == 0:
        print("read zero scripts", file=sys.stderr)
        return 1
    return 3 if findings else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
