#!/usr/bin/env python3
"""Fail when a Dockerfile or CI script runs apt-get (or apk) without the bounded retry pattern.

A mirror caught mid-sync answers 404 for a package that update listed a moment ago, so an install is only safe inside a loop that re-runs
update on failure. A RUN (or workflow/script line) that calls apt-get must hold, together:
  - apt-get -o Acquire::Retries=N on every apt-get call,
  - a for/while/until loop with `update` and `install` both inside it and a `break` on success.
apk calls must sit in a loop with a `break`. scripts/apt-install.sh is the one shared runner helper and is exempt; workflows call it.

  python3 scripts/check-apt-retry.py             scan the repository
  python3 scripts/check-apt-retry.py --self-test run the rule against good and bad samples
"""
import re
import subprocess
import sys

EXEMPT = {"scripts/apt-install.sh", "scripts/check-apt-retry.py"}
LOOP = re.compile(r"\b(for|while|until)\b[^;]*;\s*do\b(?P<body>.*?)\bdone\b", re.S)


def problems(unit: str) -> list[str]:
    out = []
    calls = re.findall(r"\bapt-get\b[^&;|]*", unit)
    if calls:
        if any("Acquire::Retries=" not in c for c in calls):
            out.append("apt-get call without -o Acquire::Retries=N")
        loops = [m.group("body") for m in LOOP.finditer(unit)]
        if not any(re.search(r"\bupdate\b", b) and re.search(r"\binstall\b", b) and re.search(r"\bbreak\b|\bexit 0\b", b) for b in loops):
            out.append("apt-get update and install are not retried together in a loop")
    if re.search(r"\bapk\s+add\b", unit):
        if not any(re.search(r"\bapk\s+add\b", m.group("body")) and "break" in m.group("body") for m in LOOP.finditer(unit)):
            out.append("apk add is not inside a retry loop")
    return out


def units(path: str, text: str):
    """Dockerfile: one RUN instruction with its continuations. Anything else: one line plus its trailing-backslash continuations."""
    lines = text.split("\n")
    i = 0
    while i < len(lines):
        start, buf = i, lines[i]
        while buf.rstrip().endswith("\\") and i + 1 < len(lines):
            i += 1
            buf += "\n" + lines[i]
        i += 1
        if not buf.lstrip().startswith("#"):
            yield start + 1, buf


def scan() -> int:
    files = subprocess.check_output(["git", "ls-files"], text=True).split("\n")
    bad = 0
    for path in files:
        if not path or path in EXEMPT or path.endswith((".md", ".dockerignore")):
            continue
        if not (path.endswith(("Dockerfile", ".sh", ".yml", ".yaml", ".mk")) or path == "Makefile"):
            continue
        try:
            text = open(path, encoding="utf-8").read()
        except (OSError, UnicodeDecodeError):
            continue
        if not re.search(r"\bapt-get\b|\bapk\s+add\b", text):
            continue
        for line, unit in units(path, text):
            if re.search(r"\bapt-get\b|\bapk\s+add\b", unit):
                # a workflow or script line calling the shared helper is already safe
                for p in problems(unit):
                    print(f"{path}:{line}: {p}")
                    bad += 1
    if bad:
        print(f"{bad} install call(s) without the retry pattern; see scripts/apt-install.sh and the Dockerfiles for it", file=sys.stderr)
    return 3 if bad else 0


def self_test() -> int:
    good = 'RUN for i in 1 2 3; do \\\n apt-get -o Acquire::Retries=5 update \\\n && apt-get -o Acquire::Retries=5 install -y x && break; \\\n sleep 1; done && rm -rf /var/lib/apt/lists/*'
    bare = "RUN apt-get update && apt-get install -y x && rm -rf /var/lib/apt/lists/*"
    noloop = "RUN apt-get -o Acquire::Retries=5 update && apt-get -o Acquire::Retries=5 install -y x"
    noupdate = 'RUN for i in 1 2; do apt-get -o Acquire::Retries=5 install -y x && break; done'
    apk_bad = "RUN apk add --no-cache ca-certificates"
    apk_good = 'RUN for i in 1 2; do apk add --no-cache ca-certificates && break; sleep 1; done'
    cases = [(good, False), (bare, True), (noloop, True), (noupdate, True), (apk_bad, True), (apk_good, False)]
    ok = True
    for text, should_fail in cases:
        if bool(problems(text)) != should_fail:
            print("self-test failed for:", text.split("\n")[0])
            ok = False
    print("self-test ok" if ok else "self-test FAILED")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(self_test() if "--self-test" in sys.argv else scan())
