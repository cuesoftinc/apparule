#!/usr/bin/env python3
"""Fails (exit 3) when a dependency has a known vulnerability the repository has not accepted.

  check-dependency-audit.py npm <dir>          npm audit --omit=dev on the lockfile in <dir>: high and critical advisories
  check-dependency-audit.py pip <requirements> pip-audit on a requirements file: every advisory (pip-audit has no severity)
  check-dependency-audit.py go <dir>           govulncheck on the module in <dir>: every advisory the code reaches

An accepted finding is a row of scripts/audit-accepted.txt: `ecosystem | advisory id | package | reason | expires`. An
advisory id is any alias the tool prints (GHSA, CVE, PYSEC, GO). A row past its date, or matching nothing, fails too, so
an acceptance is revisited and never outlives its finding. Prints what it read; a scan that read no package fails. Exit 3
when findings or stale rows exist, 1 when the tool could not run or its output could not be read. `--self-test` runs the
parsers on canned output, offline.

`--report-only` (or AUDIT_REPORT_ONLY=true) turns findings and stale or expired rows into warnings and exit 0. CI
passes it on everything but a pull request (a push to main, a manual run): the same tree just passed on its pull request, so only an advisory published since, or
an acceptance that ran out, can differ, and a merge commit that fails for that can never go green again. A tool that
could not run still exits 1. Pull requests and the daily dependency-audit.yml run enforce.
"""

import argparse
import datetime
import json
import os
import re
import subprocess
import sys
from dataclasses import dataclass

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ACCEPTED = os.path.join(ROOT, "scripts", "audit-accepted.txt")
TIMEOUT_SECONDS = 900
FAIL_SEVERITIES = {"high", "critical"}


@dataclass(frozen=True)
class Finding:
    ids: tuple
    package: str
    severity: str
    title: str


class Unreadable(Exception):
    """The tool's output is not what the parser reads."""


def parse_npm(text):
    """High and critical advisories of `npm audit --json`, and how many production packages it read."""
    try:
        data = json.loads(text)
    except ValueError as error:
        raise Unreadable(f"npm audit printed no JSON: {error}") from error
    if "vulnerabilities" not in data or "metadata" not in data:
        raise Unreadable(f"npm audit reported an error: {json.dumps(data.get('error', data))[:300]}")
    read = int(data["metadata"].get("dependencies", {}).get("prod", 0))
    found = {}
    for name, node in data["vulnerabilities"].items():
        for via in node.get("via", []):
            if not isinstance(via, dict) or via.get("severity") not in FAIL_SEVERITIES:
                continue
            advisory = (via.get("url") or "").rstrip("/").rsplit("/", 1)[-1] or str(via.get("source"))
            package = via.get("name", name)
            found[(advisory, package)] = Finding((advisory,), package, via["severity"], via.get("title", ""))
    return list(found.values()), read


def parse_pip(text):
    """Every advisory of `pip-audit --format json`, and how many packages it read."""
    try:
        data = json.loads(text)
    except ValueError as error:
        raise Unreadable(f"pip-audit printed no JSON: {error}") from error
    if "dependencies" not in data:
        raise Unreadable("pip-audit output has no dependencies list")
    found, read = [], 0
    for dependency in data["dependencies"]:
        if "skip_reason" in dependency:
            continue
        read += 1
        for vuln in dependency.get("vulns", []):
            ids = tuple([vuln["id"], *vuln.get("aliases", [])])
            found.append(Finding(ids, f"{dependency['name']} {dependency.get('version', '')}".strip(), "unrated", vuln.get("description", "")[:120]))
    return found, read


def parse_go(text):
    """The advisories govulncheck's code scan reaches (a finding with a called function), and how many it read."""
    decoder, position, messages = json.JSONDecoder(), 0, []
    text = text.strip()
    while position < len(text):
        try:
            message, end = decoder.raw_decode(text, position)
        except ValueError as error:
            raise Unreadable(f"govulncheck printed no JSON stream: {error}") from error
        messages.append(message)
        position = end
        while position < len(text) and text[position].isspace():
            position += 1
    if not any("config" in m for m in messages):
        raise Unreadable("govulncheck printed no config message; it did not run")
    osv = {m["osv"]["id"]: m["osv"] for m in messages if "osv" in m}
    read = sum(1 for m in messages if "progress" in m or "osv" in m or "finding" in m) or 1
    found = {}
    for m in messages:
        finding = m.get("finding")
        if not finding:
            continue
        trace = finding.get("trace") or []
        if not trace or not trace[0].get("function"):
            continue
        advisory = osv.get(finding["osv"], {"id": finding["osv"]})
        ids = tuple([advisory["id"], *advisory.get("aliases", [])])
        found[advisory["id"]] = Finding(ids, trace[0].get("module", ""), "unrated", advisory.get("summary", "")[:120])
    return list(found.values()), read


PARSERS = {"npm": parse_npm, "pip": parse_pip, "go": parse_go}


def load_accepted(path, today):
    rows = {}
    if not os.path.exists(path):
        return rows
    with open(path, encoding="utf-8") as handle:
        for number, raw in enumerate(handle, 1):
            text = raw.strip()
            if not text or text.startswith("#"):
                continue
            parts = [part.strip() for part in text.split("|")]
            if len(parts) != 5 or not all(parts):
                raise ValueError(f"{path}:{number}: expected `ecosystem | advisory id | package | reason | expires`")
            ecosystem, advisory, package, reason, expires = parts
            if ecosystem not in PARSERS:
                raise ValueError(f"{path}:{number}: ecosystem must be npm, pip or go")
            try:
                date = datetime.date.fromisoformat(expires)
            except ValueError as error:
                raise ValueError(f"{path}:{number}: expires must be YYYY-MM-DD") from error
            rows[(ecosystem, advisory.lower(), package)] = (date, number)
    return rows


def judge(ecosystem, findings, read, accepted, today, scope, out=sys.stdout):
    """Prints the verdict and returns the exit code; `accepted` rows this scan used are added to `used`."""
    remaining, used = [], set()
    for finding in findings:
        match = None
        for advisory in finding.ids:
            key = (ecosystem, advisory.lower(), finding.package.split(" ")[0])
            if key in accepted:
                match = key
                break
        if match is None:
            remaining.append(finding)
            continue
        used.add(match)
        if accepted[match][0] < today:
            print(f"{scope}: acceptance of {match[1]} expired {accepted[match][0]}", file=out)
            remaining.append(finding)
    for finding in remaining:
        print(f"{scope}: {finding.package}: {' '.join(finding.ids)} ({finding.severity}) {finding.title}", file=out)
    print(f"audit {ecosystem} {scope}: read {read} packages; {len(findings)} advisories, {len(remaining)} not accepted", file=out)
    if read == 0:
        print(f"audit {ecosystem} {scope}: read no package; the scan cannot vouch for anything", file=sys.stderr)
        return 1, used
    return (3 if remaining else 0), used


def stale_rows(accepted, used_by_ecosystem, ecosystems):
    """Rows of the ecosystems this run scanned that matched no advisory."""
    return sorted(key for key in accepted if key[0] in ecosystems and key not in used_by_ecosystem)


def final_code(worst, report_only, out=sys.stdout):
    """The exit code: findings (3) only warn in report-only mode; a tool that could not run (1) always fails."""
    if worst == 3 and report_only:
        print("::warning::dependency audit: findings reported, not enforced on a push to main; the daily "
              "dependency-audit run and the next pull request enforce them", file=out)
        return 0
    return worst


def run_tool(ecosystem, target):
    if ecosystem == "npm":
        command, cwd = ["npm", "audit", "--omit=dev", "--json"], target
    elif ecosystem == "pip":
        command, cwd = ["pip-audit", "-r", target, "--format", "json", "--progress-spinner", "off"], None
    else:
        command, cwd = ["govulncheck", "-format", "json", "./..."], target
    try:
        done = subprocess.run(command, cwd=cwd, capture_output=True, text=True, timeout=TIMEOUT_SECONDS, check=False)
    except (OSError, subprocess.TimeoutExpired) as error:
        raise Unreadable(f"{command[0]} could not run: {error}") from error
    if not done.stdout.strip():
        raise Unreadable(f"{command[0]} printed nothing (exit {done.returncode}): {done.stderr.strip()[:300]}")
    return done.stdout


NPM_SAMPLE = json.dumps({
    "metadata": {"dependencies": {"prod": 12}},
    "vulnerabilities": {
        "minio": {"via": ["query-string"]},
        "query-string": {"via": [
            {"source": 1, "name": "decode-uri-component", "severity": "high", "url": "https://github.com/advisories/GHSA-aaaa-bbbb-cccc", "title": "DoS"},
            {"source": 2, "name": "decode-uri-component", "severity": "moderate", "url": "https://github.com/advisories/GHSA-dddd-eeee-ffff", "title": "minor"},
        ]},
    },
})
PIP_SAMPLE = json.dumps({
    "dependencies": [
        {"name": "starlette", "version": "0.1", "vulns": [{"id": "PYSEC-2026-1", "aliases": ["CVE-2026-0001", "GHSA-gggg-hhhh-iiii"], "description": "bad"}]},
        {"name": "fastapi", "version": "0.2", "vulns": []},
        {"name": "private", "skip_reason": "not on PyPI"},
    ],
    "fixes": [],
})
GO_SAMPLE = "\n".join(json.dumps(m) for m in [
    {"config": {"protocol_version": "v1.0.0"}},
    {"progress": {"message": "Scanning"}},
    {"osv": {"id": "GO-2026-0001", "aliases": ["CVE-2026-0002"], "summary": "a reachable one"}},
    {"osv": {"id": "GO-2026-0002", "summary": "imported, never called"}},
    {"finding": {"osv": "GO-2026-0001", "trace": [{"module": "example.com/lib", "function": "Do"}]}},
    {"finding": {"osv": "GO-2026-0002", "trace": [{"module": "example.com/other"}]}},
])


def self_test():
    failures = []
    today = datetime.date(2026, 12, 10)

    def check(name, condition):
        if not condition:
            failures.append(name)

    class Sink:
        text = ""

        def write(self, value):
            self.text += value

    npm, npm_read = parse_npm(NPM_SAMPLE)
    check("npm reads production packages and keeps only high advisories", npm_read == 12 and [f.ids for f in npm] == [("GHSA-aaaa-bbbb-cccc",)])
    pip, pip_read = parse_pip(PIP_SAMPLE)
    check("pip reads packages, skips the unauditable and keeps the advisory", pip_read == 2 and len(pip) == 1 and "CVE-2026-0001" in pip[0].ids)
    golang, go_read = parse_go(GO_SAMPLE)
    check("go keeps only an advisory the code reaches", go_read > 0 and [f.ids[0] for f in golang] == ["GO-2026-0001"])

    for ecosystem, findings, read in (("npm", npm, npm_read), ("pip", pip, pip_read), ("go", golang, go_read)):
        sink = Sink()
        code, _ = judge(ecosystem, findings, read, {}, today, "t", sink)
        check(f"{ecosystem}: an unaccepted advisory exits 3", code == 3 and "not accepted" in sink.text)
        key = (ecosystem, findings[0].ids[-1].lower(), findings[0].package.split(" ")[0])
        code, used = judge(ecosystem, findings, read, {key: (datetime.date(2027, 1, 1), 1)}, today, "t", Sink())
        check(f"{ecosystem}: an accepted advisory (by any alias) passes and the row counts as used", code == 0 and key in used)
        code, _ = judge(ecosystem, findings, read, {key: (datetime.date(2026, 12, 9), 1)}, today, "t", Sink())
        check(f"{ecosystem}: an expired acceptance fails", code == 3)
        code, _ = judge(ecosystem, [], 0, {}, today, "t", Sink())
        check(f"{ecosystem}: reading no package exits 1", code == 1)
    check("a row that matched nothing is stale", stale_rows({("npm", "ghsa-x", "p"): (today, 1)}, set(), {"npm"}) == [("npm", "ghsa-x", "p")])
    check("a row of an ecosystem this run did not scan is not stale", stale_rows({("go", "go-1", "p"): (today, 1)}, set(), {"npm"}) == [])
    for bad in ("", "not json", json.dumps({"error": {"summary": "no lockfile"}})):
        try:
            parse_npm(bad)
            check("npm output that is not an audit raises", False)
        except Unreadable:
            pass
    check("report-only turns findings into a warning and exit 0", final_code(3, True, Sink()) == 0)
    check("report-only still fails when the tool could not run", final_code(1, True, Sink()) == 1)
    check("without report-only, findings fail", final_code(3, False, Sink()) == 3)
    # main() reads AUDIT_REPORT_ONLY: the same finding exits 3 enforced and 0 report-only.
    import tempfile
    with tempfile.TemporaryDirectory() as folder:
        saved, empty = os.path.join(folder, "pip.json"), os.path.join(folder, "accepted.txt")
        with open(saved, "w", encoding="utf-8") as handle:
            handle.write(PIP_SAMPLE)
        open(empty, "w", encoding="utf-8").close()
        command = [sys.executable, os.path.abspath(__file__), "--accepted", empty, "--from-file", saved, "pip", "t"]
        quiet = {"capture_output": True, "text": True, "timeout": 60, "check": False}
        enforced = subprocess.run(command, env={**os.environ, "AUDIT_REPORT_ONLY": ""}, **quiet).returncode
        reported = subprocess.run(command, env={**os.environ, "AUDIT_REPORT_ONLY": "true"}, **quiet).returncode
        check("AUDIT_REPORT_ONLY=true makes a finding exit 0 (3 without it)", (enforced, reported) == (3, 0))
    for failure in failures:
        print(f"audit self-test: {failure}", file=sys.stderr)
    if failures:
        return 3
    print("audit self-test: the npm, pip-audit and govulncheck parsers, the acceptances and the empty reads behave")
    return 0


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n\n")[0])
    parser.add_argument("--self-test", action="store_true")
    parser.add_argument("--accepted", default=ACCEPTED)
    parser.add_argument("--from-file", help="read the tool's saved output instead of running it")
    parser.add_argument("--report-only", action="store_true", default=os.environ.get("AUDIT_REPORT_ONLY") == "true",
                        help="warn on findings instead of failing (a push to main)")
    parser.add_argument("ecosystem", nargs="?", choices=sorted(PARSERS))
    parser.add_argument("targets", nargs="*")
    args = parser.parse_args()
    if args.self_test:
        return self_test()
    if not args.ecosystem or not args.targets:
        parser.error("an ecosystem and at least one target are required")
    today = datetime.date.today()
    try:
        accepted = load_accepted(args.accepted, today)
        used_all, worst = set(), 0
        for target in args.targets:
            if args.from_file:
                with open(args.from_file, encoding="utf-8") as handle:
                    text = handle.read()
            else:
                text = run_tool(args.ecosystem, target)
            findings, read = PARSERS[args.ecosystem](text)
            code, used = judge(args.ecosystem, findings, read, accepted, today, target)
            used_all |= used
            worst = max(worst, code) if code != 1 else 1
            if code == 1:
                return 1
        # A row is stale only when every target of its ecosystem was scanned in this run; a partial run cannot know.
        if args.ecosystem and not args.from_file:
            for key in stale_rows(accepted, used_all, {args.ecosystem}):
                print(f"{args.accepted}: row {accepted[key][1]} (`{key[1]}` in {key[2]}) matches no advisory", file=sys.stderr)
                worst = 3
        return final_code(worst, args.report_only)
    except (Unreadable, OSError, ValueError) as error:
        print(f"audit: {error}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    sys.exit(main())
