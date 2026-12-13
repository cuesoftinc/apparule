#!/usr/bin/env python3
"""Fails (exit 3) when a script hands a bearer token, password or key to a command as an argument.

Arguments show in every process listing on the machine; a secret travels on stdin (curl --config -, --password-stdin),
in the environment, or in a file instead. Reads the shell scripts, Makefiles and workflow run blocks git knows of
(tracked or not ignored), the process calls of every JavaScript, TypeScript, Python and Dart file, or the files given.
Exit 1 means the check could not read its input.
"""

import os
import re
import shlex
import subprocess
import sys

SECRET_NAME = re.compile(
    r"(?i)(^|_)(TOKEN|PASSWORD|PASSWD|PASS|SECRET|API_?KEY|APP_?KEY|PRIVATE_KEY|P8|CREDENTIALS?|DATABASE_URL|DB_URL|DSN"
    r"|PGPASSWORD|MYSQL_PWD)($|_)"
)
NOT_SECRET_SUFFIX = re.compile(r"(?i)_(PATH|FILE|ID|NAME|URL|ENDPOINT|SCOPE|TYPE|ALIAS)$")
VAR_REF = re.compile(r"\$\{?!?#?([A-Za-z_][A-Za-z0-9_]*)")
POSITIONAL = re.compile(r"\$\{?#?([1-9][0-9]*|@|\*)")
HEADER_NAMES = (
    r"authorization|proxy-authorization|cookie|set-cookie|[a-z0-9-]*(api|app|auth|access|secret)-?key"
    r"|[a-z0-9-]*token|[a-z0-9-]*secret|[a-z0-9-]*password"
)
HEADER_VALUE = r"(\$|%s|__CMDSUB|bearer\s|basic\s|[A-Za-z0-9._~+/=-]{16,})"
HEADER_WORD = re.compile(rf"(?i)^(-H\s*|--header=|header\s*=\s*\"?)?({HEADER_NAMES})\s*:\s*{HEADER_VALUE}")
HEADER_TEXT = re.compile(rf"(?i)(^|[\s\"'=])({HEADER_NAMES})\s*:\s*{HEADER_VALUE}")
BEARER = re.compile(r"(?i)\bbearer\s+(\$|%s|__CMDSUB|[A-Za-z0-9._~+/=-]{16,})")
URL_PASSWORD = re.compile(r"[a-z][a-z0-9+.-]*://[^\s/:@?]+:[^\s/@?]+@")
# An option whose name ends in a secret word, wherever it sits: --password, --db-password, --admin-token=, keytool's
# -storepass and -keypass, Gradle's -Pandroid.injected.signing.store.password=, Java's -Dx.keyStorePassword=.
SECRET_OPTION = re.compile(
    r"(?i)^--?([A-Za-z0-9._-]*?(password|passwd|passphrase|(?<![a-z0-9])pass|(?<=store)pass|(?<=key)pass|token|secret"
    r"|api-?key|app-?key|access-?key|private-?key|oauth2-bearer))(=(.*))?$"
)
# A key=value whose key ends in a secret word, in a URL query, a form field or a tool's setting: ?access_token=,
# -d client_secret=, --set db.password=, -var db_password=, --from-literal=password=. Its value is a variable, a command
# substitution or a long literal; a bare "key=" is the start of a string the code finishes with +.
KEY_VALUE = re.compile(
    r"(?i)(?:^|[?&;,=\s\"'])((?!-)[A-Za-z0-9_.-]*?(?:password|passwd|passphrase|token|secret|api_?key|app_?key"
    r"|access_?key|private_?key))=(\$|__CMDSUB|[A-Za-z0-9._~+/-]{16,}|$)"
)
NOT_SECRET_KEY = re.compile(r"(?i)(page|sync|continuation|resume)[_.-]?token$")
USER_OPTION = re.compile(r"^(-u|--user|--proxy-user)(=(.*))?$")
# What follows the colon is a password unless it is empty or a group id: digits, $(id -g), $GID, ${UID}.
SUB_ID = "__CMDSUB_ID__"
USER_PASSWORD = re.compile(
    rf"^[^:]*:(?!(\d+|{SUB_ID}|\$\{{?(?i:e?[ug]id|[A-Za-z0-9_]*_[ug]id|(user|group)_?id)\}}?)?$)"
)
# Options whose value names a secret rather than holding it, per command.
NAMES_SECRET = {"gcloud": {"--secret"}}
# A value that names where the secret is rather than holding it: openssl's env:, file: and fd:, docker's id=,src=.
SECRET_REFERENCE = re.compile(r"^(env|file|fd):|^stdin$|^id=[^,]+,(src|source|env)=")
LITERAL_PASS = re.compile(r"^pass:.")
TOKEN_COMMAND = re.compile(
    r"print-access-token|print-identity-token|doppler\s+secrets\s+(get|download)|find-generic-password"
    r"|secrets\s+versions\s+access|get-secret-value|gh\s+auth\s+token"
)
TOKEN_FIELD = re.compile(
    r"(?i)(\.|\[\s*[\"'])(access_?token|id_?token|refresh_?token|auth_?token|token|client_?secret|private_?key|api_?key"
    r"|password|passwd|secret)\b"
)
FUNCTION_DEF = re.compile(r"(?m)^\s*(function\s+)?([A-Za-z_][A-Za-z0-9_-]*)\s*\(\)\s*\{")
SUB_PLAIN = "__CMDSUB__"
ID_COMMAND = re.compile(r"^\s*id\s+-[ugGnr]+(\s+[A-Za-z0-9_.-]+)?\s*$")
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
# Options that take the next word as their value, per wrapper; NAME=value words and options are the wrapper's own
# arguments and are checked like any other.
WRAPPERS = {
    "exec": {"-a"},
    "command": set(),
    "nohup": set(),
    "env": {"-u", "--unset", "-C", "--chdir", "-S", "--split-string"},
    "sudo": {
        "-u",
        "-g",
        "-C",
        "-D",
        "-h",
        "-p",
        "-r",
        "-t",
        "-U",
        "--user",
        "--group",
        "--chdir",
        "--host",
        "--prompt",
    },
    "nice": {"-n", "--adjustment"},
    "timeout": {"-s", "--signal", "-k", "--kill-after"},
    "xargs": {"-I", "-L", "-n", "-P", "-s", "-d", "-E", "-a", "--delimiter", "--max-args", "--max-procs", "--arg-file"},
    "doppler": {"-p", "--project", "-c", "--config", "--token", "--scope", "--fallback", "--command", "--mount"},
}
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

# Per file: shell variables holding a secret, make variables holding one, and the function bodies being read.
TAINTED = set()
MAKE_TAINTED = set()
CTX = {"stack": [], "depth": 0, "shifted": set(), "fn": None}
# Across files: positions each shell function receives a secret at, the position from which "$@" handed it on holds
# secrets, the functions called anywhere, and those whose output reaches the terminal at some call.
POS = {}
POS_FROM = {}
CALLED = set()
LOOSE = set()


def is_loose(fn):
    """Whether what fn prints can reach the terminal; top level and uncalled functions always can."""
    return fn is None or fn in LOOSE or fn not in CALLED


def is_secret_name(name):
    if name in TAINTED:
        return True
    upper = re.sub(r"([a-z0-9])([A-Z])", r"\1_\2", name).upper()
    if upper.endswith(("DATABASE_URL", "DB_URL")):
        return True
    if NOT_SECRET_SUFFIX.search(upper):
        return False
    return bool(SECRET_NAME.search(upper))


def positional_reason(word):
    fn = CTX["fn"]
    held, start = POS.get(fn, set()), POS_FROM.get(fn)
    if not held and start is None:
        return None
    shifted = fn in CTX["shifted"]
    for p in POSITIONAL.findall(word):
        if (
            p in "@*"
            or int(p) in held
            or (start is not None and (shifted or int(p) >= start))
            or (shifted and any(q >= int(p) for q in held))
        ):
            return f"expands ${p}, which {fn} receives holding a secret"
    return None


def named_reason(word):
    for name in VAR_REF.findall(word):
        if is_secret_name(name):
            return f"expands ${name}"
    if SUB_SECRET in word:
        return "carries a token printed by a command substitution"
    return None


def key_value_reason(word, open_end=False):
    """Why a word holds a secret as key=value, or None; open_end also takes a key= the word ends with."""
    for m in KEY_VALUE.finditer(word):
        if NOT_SECRET_KEY.search(m.group(1)) or (not m.group(2) and not open_end):
            continue
        return f"carries {m.group(1)}= with a value"
    return None


def secret_reason(word, values_only=False):
    """Why an argument word carries a secret, or None; values_only ignores literal header text."""
    why = named_reason(word) or positional_reason(word)
    if why or values_only:
        return why
    if HEADER_WORD.search(word) or BEARER.search(word):
        return "carries a credential header"
    if URL_PASSWORD.search(word):
        return "carries a URL with a password"
    return key_value_reason(word)


def text_holds_secret(text):
    """Whether the output of a command substitution or $(shell) is a secret."""
    return bool(
        TOKEN_COMMAND.search(text)
        or TOKEN_FIELD.search(text)
        or any(is_secret_name(n) for n in VAR_REF.findall(text))
        or positional_reason(text)
        or HEADER_TEXT.search(text)
        or BEARER.search(text)
    )


MAKE_ASSIGN = re.compile(r"^(?:override\s+|export\s+)*([A-Za-z_][A-Za-z0-9_.-]*)\s*(?:\?|:{1,3}|\+|!)?=\s*(.*)$")


def make_lines(text):
    """Logical lines of a Makefile with their first line numbers."""
    lines, i = text.split("\n"), 0
    while i < len(lines):
        start, buf = i + 1, lines[i]
        while buf.endswith("\\") and i + 1 < len(lines):
            i += 1
            buf = buf[:-1] + " " + lines[i].lstrip()
        yield start, buf
        i += 1


def make_refs(s):
    """Each $(...) or ${...} make expands in s, as its content; $$ is a literal dollar."""
    i = 0
    while i < len(s) - 1:
        if s[i] != "$":
            i += 1
            continue
        if s[i + 1] == "$":
            i += 2
            continue
        if s[i + 1] in "({":
            opener, closer = s[i + 1], ")" if s[i + 1] == "(" else "}"
            depth, j = 0, i + 1
            while j < len(s):
                if s[j] == opener:
                    depth += 1
                elif s[j] == closer:
                    depth -= 1
                    if depth == 0:
                        break
                j += 1
            yield s[i + 2 : j]
        i += 2


def make_secret(content):
    """Why a make expansion yields a secret, or None."""
    m = re.match(r"^([A-Za-z_][A-Za-z0-9_.-]*)(:.*)?$", content)
    if m and (is_secret_name(m.group(1)) or m.group(1) in MAKE_TAINTED):
        return f"$({m.group(1)})"
    if content.startswith("shell ") and text_holds_secret(content):
        return "$(shell ...) printing a secret"
    return None


def check_make(text, rel, findings):
    """make pastes every $(VAR) into the text it hands to /bin/sh -c, so a secret make expansion is an argument."""
    MAKE_TAINTED.clear()
    for _ in range(5):
        before = set(MAKE_TAINTED)
        for _, buf in make_lines(text):
            m = None if buf.startswith("\t") else MAKE_ASSIGN.match(buf)
            if m and (
                any(make_secret(c) for c in make_refs(m.group(2)))
                or HEADER_TEXT.search(m.group(2))
                or BEARER.search(m.group(2))
                or URL_PASSWORD.search(m.group(2))
            ):
                MAKE_TAINTED.add(m.group(1))
        if MAKE_TAINTED == before:
            break
    read = 0
    for line, buf in make_lines(text):
        read += 1 if buf.strip() else 0
        recipe = buf.startswith("\t")
        if not recipe:
            buf = re.sub(r"(?<!\\)#.*$", "", buf)
        for content in make_refs(buf):
            if content.startswith("shell ") and any(make_secret(c) for c in make_refs(content)):
                findings.append(f"{rel}:{line}: $(shell ...) pastes a secret make variable into its command line")
            elif recipe:
                why = make_secret(content)
                if why:
                    findings.append(
                        f"{rel}:{line}: recipe pastes {why} into the shell's command line; export it and let the shell read it"
                    )
    return read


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
    """Replaces each $( ... ), <( ... ) and >( ... ) with a placeholder after checking its inside as statements."""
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
        if quote == "" and text.startswith(("<(", ">("), i):
            end = close_paren(text, i + 2)
            check_statement(text[i + 2 : end], findings, line, path, captured=True, functions=functions)
            out.append("/dev/fd/63")
            i = end + 1
            continue
        if text.startswith("$(", i):
            end = close_paren(text, i + 2)
            inner = text[i + 2 : end]
            check_statement(inner, findings, line, path, captured=True, functions=functions)
            out.append(SUB_SECRET if text_holds_secret(inner) else SUB_ID if ID_COMMAND.match(inner) else SUB_PLAIN)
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
    """Simple commands as (words, separator after, function whose body holds them); && and || inside [[ ]] stay in
    their test. Tracks function bodies through their braces."""
    segs, cur, in_test, cur_fn = [], [], False, None
    for k, tok in enumerate(toks):
        if tok == "[[":
            in_test = True
        elif tok == "]]":
            in_test = False
        elif tok == "{":
            CTX["depth"] += 1
            name = None
            if k >= 3 and toks[k - 2 : k] == ["(", ")"]:
                name = toks[k - 3]
            elif k >= 2 and toks[k - 2] == "function":
                name = toks[k - 1]
            if name and re.match(r"^[A-Za-z_][A-Za-z0-9_-]*$", name):
                CTX["stack"].append((name, CTX["depth"]))
        elif tok == "}":
            if CTX["stack"] and CTX["stack"][-1][1] == CTX["depth"]:
                CTX["shifted"].discard(CTX["stack"].pop()[0])
            CTX["depth"] = max(0, CTX["depth"] - 1)
        if tok == "(" and toks[k + 1 : k + 2] == [")"] and cur and (len(cur) == 1 or cur[-2:-1] == ["function"]):
            cur = []  # a function definition's name, not a call
        elif tok == "{" and len(cur) >= 2 and cur[-2] == "function":
            del cur[-2:]
            if not cur:
                cur_fn = CTX["stack"][-1][0]
            cur.append(tok)
        elif tok in SEPARATORS and not (in_test and tok in {"&&", "||", "(", ")"}):
            segs.append((cur, tok, cur_fn))
            cur = []
        else:
            if not cur:
                cur_fn = CTX["stack"][-1][0] if CTX["stack"] else None
            cur.append(tok)
    segs.append((cur, None, cur_fn))
    return [(w, sep, fn) for w, sep, fn in segs if w]


ASSIGNMENT = re.compile(r"^([A-Za-z_][A-Za-z0-9_]*)(\[[^]]*\])?\+?=(.*)$", re.DOTALL)


def taint(word):
    """A variable assigned from a secret, or a credential header around any value, holds a secret too."""
    m = ASSIGNMENT.match(word)
    if m and secret_reason(m.group(3)):
        TAINTED.add(m.group(1))


def check_args(cmd, args, findings, path, line):
    for j, w in enumerate(args):
        why = secret_reason(w)
        if why:
            findings.append(f"{path}:{line}: {cmd} argument {why}")
            return
        m = SECRET_OPTION.match(w)
        if m and w.split("=")[0] in NAMES_SECRET.get(os.path.basename(cmd), ()):
            m = None
        value = (m.group(4) if m.group(3) else args[j + 1] if j + 1 < len(args) else "") if m else ""
        if value and not (m.group(3) is None and value.startswith("-")) and not SECRET_REFERENCE.match(value):
            findings.append(f"{path}:{line}: {cmd} takes a secret through {w.split('=')[0]}")
            return
        if LITERAL_PASS.match(w) and j > 0 and args[j - 1].startswith("-"):
            findings.append(f"{path}:{line}: {cmd} takes a literal password through {args[j - 1]} {w[:5]}")
            return
        m = USER_OPTION.match(w)
        value = (m.group(3) if m.group(2) else args[j + 1] if j + 1 < len(args) else "") if m else ""
        if USER_PASSWORD.match(value):
            findings.append(f"{path}:{line}: {cmd} takes a user:password through {m.group(1)}")
            return


def unwrap(words, findings, path, line):
    """Drops env, sudo, doppler run and the like in front of a command, checking their own arguments; also says whether
    the command then runs as a program of its own, where even printf and echo take their arguments in the listing."""
    external = False
    while words and words[0] in WRAPPERS:
        wrapper = words[0]
        if wrapper == "doppler" and words[1:2] != ["run"]:
            break
        own, k, duration = [], 2 if wrapper == "doppler" else 1, wrapper != "timeout"
        while k < len(words):
            w = words[k]
            if w == "--":
                k += 1
                break
            if w.startswith("-") and len(w) > 1:
                own.append(w)
                if "=" not in w and w in WRAPPERS[wrapper] and k + 1 < len(words):
                    own.append(words[k + 1])
                    k += 1
            elif re.match(r"^[A-Za-z_][A-Za-z0-9_]*=", w):
                own.append(w)
            elif not duration:
                duration = True
            else:
                break
            k += 1
        check_args(wrapper, own, findings, path, line)
        words = words[k:]
        external = external or wrapper != "command"
    return words, external


def check_statement(text, findings, line, path, captured=False, functions=frozenset()):
    if not captured:
        CTX["fn"] = CTX["stack"][-1][0] if CTX["stack"] else None
    text = extract(text, findings, line, path, functions)
    try:
        toks = tokens(text)
    except ValueError as err:
        raise ValueError(f"{path}:{line}: cannot split: {err}") from err
    segs = segments(toks)
    for idx, (words, sep, fn) in enumerate(segs):
        CTX["fn"] = fn
        words = list(words)
        while words and words[0] in SKIP_PREFIX:
            words.pop(0)
        while words and ASSIGNMENT.match(words[0]):
            taint(words.pop(0))
        words, external = unwrap(words, findings, path, line)
        if not words:
            continue
        # A command named by its path is a program, never the builtin: /usr/bin/printf shows its arguments.
        external = external or "/" in words[0]
        cmd = os.path.basename(words[0])
        if cmd in {"local", "export", "declare", "readonly", "typeset"}:
            for w in words[1:]:
                taint(w)
        if cmd == "shift" and fn:
            CTX["shifted"].add(fn)
        if cmd in WHOLE_BUILTINS or cmd.endswith("()"):
            continue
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
        piped = sep in {"|", "|&"} or (captured and idx == len(segs) - 1)
        contained = piped or redirected_to_file
        if external:
            check_args(cmd, args, findings, path, line)
            continue
        if cmd in functions:
            # A function runs in this shell: what it receives is checked where its body hands it on.
            CALLED.add(cmd)
            if not contained and is_loose(fn):
                LOOSE.add(cmd)
            held = POS.setdefault(cmd, set())
            for k, w in enumerate(args, start=1):
                if secret_reason(w):
                    if re.search(r"\$\{?[@*]", w):
                        POS_FROM[cmd] = min(k, POS_FROM.get(cmd, k))
                    else:
                        held.add(k)
            continue
        if cmd in PRINTERS:
            if cmd == "printf" and args[:1] == ["-v"]:
                continue
            if contained:
                nxt = segs[idx + 1][0] if piped and idx + 1 < len(segs) else []
                if nxt[:1] == ["xargs"] and any(secret_reason(w, values_only=True) for w in args):
                    findings.append(f"{path}:{line}: xargs turns the secret {cmd} pipes to it into arguments")
                continue
            for w in args:
                why = (named_reason(w) or positional_reason(w)) if is_loose(fn) else None
                if why:
                    findings.append(f"{path}:{line}: {cmd} prints a secret to the output ({why})")
                    break
            continue
        check_args(cmd, args, findings, path, line)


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


# Process calls in JavaScript, TypeScript, Python and Dart: what each language hands to a new process's arguments.
CODE_EXT = {".mjs": "js", ".cjs": "js", ".js": "js", ".ts": "js", ".tsx": "js", ".py": "py", ".dart": "dart"}
SPAWN = {
    "js": re.compile(
        r"(?<![\w.$])(execFileSync|execFile|execSync|exec|spawnSync|spawn|fork)\s*\("
        r"|\b[A-Za-z_$][\w$]*\.(execFileSync|execFile|execSync|spawnSync|spawn|fork)\s*\("
    ),
    "py": re.compile(
        r"\b(subprocess\.(run|call|check_call|check_output|Popen|getoutput|getstatusoutput)"
        r"|os\.(system|popen|exec[lv]p?e?|spawn[lv]p?e?|posix_spawnp?)|asyncio\.create_subprocess_(exec|shell)|pty\.spawn)\s*\("
    ),
    "dart": re.compile(r"\bProcess\.(run|runSync|start)\s*\("),
}
ASSIGN_CODE = {
    "js": re.compile(r"\b(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=(?!=)"),
    "py": re.compile(r"(?m)^\s*([A-Za-z_]\w*)\s*(?::[^=\n]+)?=(?!=)"),
    "dart": re.compile(r"\b(?:final|var|const|late|String\??|List<[\w?]+>\??)\s+([A-Za-z_]\w*)\s*=(?!=)"),
}
GROW_CODE = re.compile(r"\b([A-Za-z_$][\w$]*)\.(append|extend|push|add|addAll|insert|unshift)\s*\(")
CODE_TAINTED = set()


def code_strings(text, i, lang):
    """Reads the string literal at i: (end index, its text, the code inside its interpolations)."""
    j = i
    while text[j] in "fFrRbBuU":
        j += 1
    q = text[j]
    triple = text.startswith(q * 3, j)
    close = q * 3 if triple else q
    raw = lang in ("py", "dart") and any(ch in "rR" for ch in text[i:j])
    interp = (
        lang == "dart" and not raw or lang == "js" and q == "`" or lang == "py" and any(ch in "fF" for ch in text[i:j])
    )
    j += len(close)
    body, code = [], []
    while j < len(text):
        if text.startswith(close, j):
            return j + len(close), "".join(body), code
        c = text[j]
        if c == "\\" and not raw:
            body.append(text[j : j + 2])
            j += 2
            continue
        if interp and (
            (lang in ("js", "dart") and text.startswith("${", j))
            or (lang == "py" and c == "{" and text[j + 1 : j + 2] != "{")
        ):
            start = j + (2 if c == "$" else 1)
            end = code_close(text, start, lang, "{", "}")
            code.append(text[start:end])
            body.append("${}")
            j = end + 1
            continue
        if interp and lang == "dart" and c == "$" and re.match(r"[A-Za-z_]", text[j + 1 : j + 2]):
            m = re.match(r"[A-Za-z_]\w*", text[j + 1 :])
            code.append(m.group(0))
            body.append("${}")
            j += 1 + m.end()
            continue
        if not triple and c == "\n":
            break
        body.append(c)
        j += 1
    return j, "".join(body), code


def string_start(text, i, lang):
    """Whether a string literal opens at i."""
    c = text[i]
    if c in "'\"" or (c == "`" and lang == "js"):
        return True
    if (lang == "py" and c in "fFrRbBuU") or (lang == "dart" and c in "rR"):
        if i > 0 and re.match(r"[\w$]", text[i - 1]):
            return False
        return bool(re.match(r"[fFrRbBuU]{1,2}['\"]" if lang == "py" else r"[rR]['\"]", text[i:]))
    return False


def code_close(text, i, lang, opener="(", closer=")"):
    """Index of the bracket closing at depth 0 from i, skipping strings and comments."""
    depth = 0
    while i < len(text):
        c = text[i]
        if string_start(text, i, lang):
            i = code_strings(text, i, lang)[0]
            continue
        if lang == "py" and c == "#" or lang != "py" and text.startswith("//", i):
            while i < len(text) and text[i] != "\n":
                i += 1
            continue
        if lang != "py" and text.startswith("/*", i):
            end = text.find("*/", i + 2)
            i = len(text) if end < 0 else end + 2
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0 and c == closer:
                return i
            depth -= 1
        i += 1
    return len(text)


def split_args(text, lang):
    """Top-level comma-separated pieces of an argument list."""
    pieces, depth, i, start = [], 0, 0, 0
    while i < len(text):
        c = text[i]
        if string_start(text, i, lang):
            i = code_strings(text, i, lang)[0]
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            depth -= 1
        elif c == "," and depth == 0:
            pieces.append(text[start:i].strip())
            start = i + 1
        i += 1
    pieces.append(text[start:].strip())
    return [p for p in pieces if p]


def code_secret(expr, lang):
    """Why an expression handed to a process's arguments carries a secret, or None."""
    i, code, prev_body, gcloud = 0, [], "", False
    while i < len(expr):
        c = expr[i]
        if string_start(expr, i, lang):
            end, body, inner = code_strings(expr, i, lang)
            prev = "".join(code).rstrip()
            if (
                re.match(r"^[A-Za-z_][A-Za-z0-9_]*$", body)
                and is_secret_name(body)
                and re.search(r"(\[|get(env)?\()$", prev)
            ):
                return f"reads the secret {body}"
            if HEADER_WORD.search(body.replace("${}", "$")) or BEARER.search(body.replace("${}", "$")):
                return "carries a credential header"
            if URL_PASSWORD.search(body):
                return "carries a URL with a password"
            why = key_value_reason(body.replace("${}", "$"), open_end=expr[end:].lstrip().startswith("+"))
            if why:
                return why
            gcloud = gcloud or os.path.basename(body) == "gcloud"
            if SECRET_OPTION.match(body) and not (gcloud and body.split("=")[0] in NAMES_SECRET["gcloud"]):
                return f"passes {body.split('=')[0]}"
            m = USER_OPTION.match(prev_body)
            if m and m.group(2) is None and USER_PASSWORD.match(body):
                return f"passes a user:password through {m.group(1)}"
            m = USER_OPTION.match(body)
            if m and m.group(2) and USER_PASSWORD.match(m.group(3)):
                return f"passes a user:password through {m.group(1)}"
            prev_body = body
            for piece in inner:
                why = code_secret(piece, lang)
                if why:
                    return why
            code.append(" ")
            i = end
            continue
        code.append(c)
        i += 1
    for name in re.findall(r"[A-Za-z_$][\w$]*", "".join(code)):
        if name in CODE_TAINTED or is_secret_name(name.lstrip("$")):
            return f"uses {name}"
    return None


def statement_end(text, i, lang):
    """End of the expression starting at i: a newline or ; outside brackets."""
    depth = 0
    while i < len(text):
        c = text[i]
        if string_start(text, i, lang):
            i = code_strings(text, i, lang)[0]
            continue
        if c in "([{":
            depth += 1
        elif c in ")]}":
            if depth == 0:
                return i
            depth -= 1
        elif depth == 0 and (c == ";" or c == "\n"):
            return i
        i += 1
    return i


def check_code(rel, text, findings):
    """Checks each process call of one source file; returns how many it read."""
    lang = CODE_EXT[os.path.splitext(rel)[1]]
    if lang == "js" and "child_process" not in text:
        return 0
    CODE_TAINTED.clear()
    for _ in range(5):
        before = set(CODE_TAINTED)
        for m in ASSIGN_CODE[lang].finditer(text):
            end = statement_end(text, m.end(), lang)
            if code_secret(text[m.end() : end], lang) or TOKEN_COMMAND.search(text[m.end() : end]):
                CODE_TAINTED.add(m.group(1))
        for m in GROW_CODE.finditer(text):
            end = code_close(text, m.end(), lang)
            if code_secret(text[m.end() : end], lang):
                CODE_TAINTED.add(m.group(1))
        if CODE_TAINTED == before:
            break
    calls = 0
    for m in SPAWN[lang].finditer(text):
        name = m.group(0).rstrip("( \t")
        end = code_close(text, m.end(), lang)
        pieces = split_args(text[m.end() : end], lang)
        line = text.count("\n", 0, m.start()) + 1
        calls += 1
        handed = []
        for k, piece in enumerate(pieces):
            if lang == "js":
                if piece.startswith("{") or k >= (1 if re.search(r"exec(Sync)?$", name) else 2):
                    continue
            elif lang == "py":
                kw = re.match(r"^([A-Za-z_]\w*)\s*=(?!=)", piece)
                if kw:
                    if kw.group(1) == "args":
                        handed.append(piece[kw.end() :])
                    continue
                if re.search(r"(exec|spawn)[lv]p?e$", name) and k == len(pieces) - 1:
                    continue
            elif re.match(r"^[A-Za-z_]\w*\s*:(?!:)", piece):
                continue
            handed.append(piece)
        for piece in handed:
            why = code_secret(piece, lang)
            if why:
                findings.append(f"{rel}:{line}: {name} argument {why}")
                break
    return calls


def git_files(root):
    out = subprocess.run(
        ["git", "-C", root, "ls-files", "--cached", "--others", "--exclude-standard"],
        check=True,
        capture_output=True,
        text=True,
    ).stdout.split("\n")
    return sorted(
        {rel for rel in out if rel and "/node_modules/" not in rel and os.path.isfile(os.path.join(root, rel))}
    )


def shell_file(root, rel):
    base = os.path.basename(rel)
    if rel.endswith((".sh", ".bash", ".mk")) or base == "Makefile" or re.match(r"^\.github/workflows/.*\.ya?ml$", rel):
        return True
    if "." in base:
        return False
    try:
        with open(os.path.join(root, rel), encoding="utf-8") as fh:
            return bool(re.match(r"^#!.*\b(ba|z)?sh\b", fh.readline()))
    except (OSError, UnicodeDecodeError):
        return False


def check_file(rel, text, findings, functions):
    """Checks one shell file's statements; returns how many it read."""
    statements = 0
    CTX.update(stack=[], depth=0, shifted=set(), fn=None)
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
    makefile = os.path.basename(rel) == "Makefile" or rel.endswith(".mk")
    if makefile:
        statements += check_make(text, rel, findings)
    for line, stmt in clean(text, makefile=makefile):
        statements += 1
        check_statement(stmt, findings, line, rel, functions=functions)
    return statements


def main(argv):
    root = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
    files = argv[1:] or git_files(root)
    base = os.getcwd() if argv[1:] else root
    shell, code = [], []
    for rel in files:
        if os.path.splitext(rel)[1] in CODE_EXT:
            code.append(rel)
        elif argv[1:] or shell_file(root, rel):
            shell.append(rel)
    texts = {}
    for rel in shell + code:
        try:
            with open(os.path.join(base, rel), encoding="utf-8") as fh:
                texts[rel] = fh.read()
        except UnicodeDecodeError:
            texts[rel] = ""
        except OSError as err:
            print(f"cannot read {rel}: {err}", file=sys.stderr)
            return 1
    functions = frozenset(m.group(2) for rel in shell for m in FUNCTION_DEF.finditer(texts[rel]))
    findings, statements, calls, call_files = [], 0, 0, 0
    try:
        for n in range(6):
            if n == 1:
                LOOSE.clear()  # CALLED is whole after one pass; looseness read before that was a guess
            before = ({k: set(v) for k, v in POS.items()}, dict(POS_FROM), set(LOOSE))
            for rel in shell:
                TAINTED.clear()
                for _ in range(5):
                    seen = set(TAINTED)
                    check_file(rel, texts[rel], [], functions)
                    if TAINTED == seen:
                        break
            if n > 0 and ({k: set(v) for k, v in POS.items()}, dict(POS_FROM), set(LOOSE)) == before:
                break
        for rel in shell:
            TAINTED.clear()
            for _ in range(5):
                seen = set(TAINTED)
                check_file(rel, texts[rel], [], functions)
                if TAINTED == seen:
                    break
            statements += check_file(rel, texts[rel], findings, functions)
        for rel in code:
            TAINTED.clear()
            read = check_code(rel, texts[rel], findings)
            calls += read
            call_files += 1 if read else 0
    except ValueError as err:
        print(err, file=sys.stderr)
        return 1
    findings = list(dict.fromkeys(findings))
    for f in findings:
        print(f)
    print(
        f"checked {statements} statements in {len(shell)} shell files and {calls} process calls in {call_files} other files, "
        f"{len(findings)} pass a secret as an argument"
    )
    if statements + calls == 0 or (not argv[1:] and (statements == 0 or calls == 0)):
        print("read zero scripts or zero process calls", file=sys.stderr)
        return 1
    return 3 if findings else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
