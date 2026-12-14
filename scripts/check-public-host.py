#!/usr/bin/env python3
"""Fails (exit 3) when a user-facing string or link in the app, the web or the API names apparule.cuesoft.io.

apparule.com is the public host of Apparule: every link a person sees, shares or is sent to names it. Each codebase has one
source for it (mobile/flutter/lib/src/core/public_origin.dart, web/src/lib/site.ts, WEB_URL read by
api/common/internal/config/config.go), and apparule.cuesoft.io is the staging and open-source deployment, never a link a
person is given. Scans mobile/flutter/lib (Dart and the ARB catalogs), web/src and api; tests, generated code and
dependencies are skipped. A contract schema's `$id` is an identifier the validators load from disk, never fetched, so it
may keep its host; any other line the code needs to keep is listed in ALLOWED as `(path, text the line contains, reason)`.
An entry that matches nothing fails too, so the list cannot outlive its line. Exit 3 on findings or stale entries, 1 when
the check read no file. `--self-test` plants a line in each scanned tree and requires the check to catch it.
"""

import argparse
import os
import re
import sys
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OLD_HOST = "apparule.cuesoft.io"
SCAN_DIRS = ["mobile/flutter/lib", "web/src", "api"]
EXTENSIONS = {
    ".dart", ".arb", ".ts", ".tsx", ".js", ".mjs", ".json", ".go", ".py", ".html", ".txt", ".yaml", ".yml", ".tmpl",
}
SKIP_DIRS = {
    "node_modules", "dist", "build", ".next", ".venv", "venv", "__pycache__", "tests", "testdata", "generated", ".git",
    "coverage", ".dart_tool",
}
SKIP_FILE = re.compile(r"(_test\.go|_test\.dart|\.test\.[tj]sx?|\.spec\.[tj]sx?|(^|/)test_[^/]*\.py|\.g\.dart|\.d\.ts)$")
# A contract schema's identifier, which the Go and Node validators register from disk under this host.
SCHEMA_ID = re.compile(r'^\s*"\$id"\s*:\s*"https://apparule\.cuesoft\.io/contract/[^"]+"\s*,?\s*$')

ALLOWED = [
    ("web/src/lib/site.ts", 'OPEN_SOURCE_URL = "https://apparule.cuesoft.io"',
     "the open-source edition's own origin (NEXT_PUBLIC_EDITION=open-source, the staging deployment)"),
    ("web/src/lib/client-address.ts", "the hosted.app address and through apparule.cuesoft.io",
     "a comment recording what the staging logs showed"),
    ("api/common/internal/kafka/contract.go", 'schemaBase = "https://apparule.cuesoft.io/contract/"',
     "must equal the contract schemas' $id; registered from disk, never fetched"),
    ("api/uploads/src/contract/contract.service.ts", 'BASE = "https://apparule.cuesoft.io/contract/"',
     "must equal the contract schemas' $id; registered from disk, never fetched"),
    ("api/common/internal/localseed/guard.go", "staging at apparule.cuesoft.io",
     "a comment naming the staging deployment the sandbox seed may write to"),
]


def scanned_files(root):
    for top in SCAN_DIRS:
        base = os.path.join(root, top)
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = sorted(d for d in dirnames if d not in SKIP_DIRS)
            for name in sorted(filenames):
                path = os.path.join(dirpath, name)
                rel = os.path.relpath(path, root).replace(os.sep, "/")
                if os.path.splitext(name)[1] in EXTENSIONS and not SKIP_FILE.search(rel):
                    yield rel, path


def check(root):
    findings, used, read = [], set(), 0
    for rel, path in scanned_files(root):
        read += 1
        try:
            with open(path, encoding="utf-8") as handle:
                lines = handle.readlines()
        except (UnicodeDecodeError, OSError):
            continue
        for number, line in enumerate(lines, 1):
            if OLD_HOST not in line:
                continue
            if rel.startswith("api/") and rel.endswith(".schema.json") and SCHEMA_ID.match(line):
                continue
            entry = next((i for i, (p, text, _) in enumerate(ALLOWED) if p == rel and text in line), None)
            if entry is not None:
                used.add(entry)
                continue
            findings.append(f"{rel}:{number}: {line.strip()}")
    stale = [f"{p} | {text}" for i, (p, text, _) in enumerate(ALLOWED) if i not in used and os.path.exists(os.path.join(root, p))]
    return findings, stale, read


def report(root):
    findings, stale, read = check(root)
    if read == 0:
        print("check-public-host: read no file", file=sys.stderr)
        return 1
    for finding in findings:
        print(f"names {OLD_HOST}, not the public host apparule.com: {finding}")
    for entry in stale:
        print(f"allowed line no longer exists, remove it from ALLOWED: {entry}")
    if findings or stale:
        print(
            f"\n{len(findings)} line(s) name {OLD_HOST}. Use the codebase's public origin: kPublicOrigin (Flutter), "
            "siteUrl() (web), WEB_URL / Config.Ads.PublicWebURL (Go).",
            file=sys.stderr,
        )
        return 3
    print(f"check-public-host: {read} files read, no user-facing {OLD_HOST}")
    return 0


PLANTS = {
    "mobile/flutter/lib/src/core/planted.dart": "const String kLink = 'https://apparule.cuesoft.io/u/ada';\n",
    "mobile/flutter/lib/l10n/app_en.arb": '{\n  "helper": "Your page: apparule.cuesoft.io/{username}"\n}\n',
    "web/src/lib/planted.ts": 'export const link = "https://apparule.cuesoft.io/p/1";\n',
    "api/common/internal/service/planted.go": 'package service\n\nconst back = "https://apparule.cuesoft.io/orders/paid"\n',
    "api/commerce/app/planted.py": 'WEB = "https://apparule.cuesoft.io"\n',
    "api/common/contract/planted.schema.json": '{\n  "title": "see https://apparule.cuesoft.io/contract/x"\n}\n',
}
CLEAN = {
    "web/src/lib/clean.test.ts": 'expect(url).toBe("https://apparule.cuesoft.io/p/1");\n',
    "api/common/contract/clean.schema.json": '{\n  "$id": "https://apparule.cuesoft.io/contract/clean.schema.json",\n}\n',
    "web/src/lib/site.ts": 'export const OPEN_SOURCE_URL = "https://apparule.cuesoft.io";\n',
}


def self_test():
    with tempfile.TemporaryDirectory() as root:
        for rel, body in {**PLANTS, **CLEAN}.items():
            path = os.path.join(root, rel)
            os.makedirs(os.path.dirname(path), exist_ok=True)
            with open(path, "w", encoding="utf-8") as handle:
                handle.write(body)
        findings, _, _ = check(root)
        caught = {finding.split(":", 1)[0] for finding in findings}
        missed = sorted(set(PLANTS) - caught)
        wrong = sorted(caught - set(PLANTS))
        if missed or wrong:
            print(f"self-test failed: missed {missed}, flagged clean {wrong}", file=sys.stderr)
            return 1
    print(f"check-public-host self-test: caught all {len(PLANTS)} planted lines, passed {len(CLEAN)} allowed ones")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--self-test", action="store_true")
    args = parser.parse_args()
    return self_test() if args.self_test else report(ROOT)


if __name__ == "__main__":
    sys.exit(main())
