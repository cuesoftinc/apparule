#!/usr/bin/env python3
"""Fails (exit 3) when a build-and-test.yml job would be skipped on every pull request because a job it needs is skipped there.

GitHub skips a job when any job it needs, directly or through others, was skipped, unless the job's `if:` calls a status
function (always(), cancelled(), failure() or success()). The gate job runs only on push, so every job below it must say
`!cancelled() && !failure() && ...`; without it the job never runs on a pull request and CI still reports green (17-19 Dec 2026,
23 jobs). Jobs are read as text, so the check needs no YAML library. Exit 1 when it read no job. `--self-test` breaks a
workflow one way at a time and requires a finding.
"""

import re
import sys

WORKFLOW = ".github/workflows/build-and-test.yml"
PUSH_ONLY = "gate"
STATUS = re.compile(r"\b(always|cancelled|failure|success)\(\)")


def jobs(text):
    body = text.split("\njobs:\n", 1)[1] if "\njobs:\n" in text else ""
    out, name, in_list = {}, None, False
    for line in body.splitlines():
        m = re.match(r"^  ([\w-]+):\s*$", line)
        if m:
            name, in_list = m.group(1), False
            out[name] = {"needs": [], "if": None}
            continue
        if name is None:
            continue
        item = re.match(r"^      - ([\w-]+)\s*$", line)
        if in_list and item:
            out[name]["needs"].append(item.group(1))
            continue
        in_list = False
        m = re.match(r"^    needs:\s*(.*)$", line)
        if m:
            v = m.group(1).strip()
            if not v:
                in_list = True
            elif v.startswith("["):
                out[name]["needs"] = [x.strip() for x in v.strip("[]").split(",") if x.strip()]
            else:
                out[name]["needs"] = [v]
            continue
        m = re.match(r"^    if:\s*(.*)$", line)
        if m:
            out[name]["if"] = m.group(1)
    return out


def problems(text):
    js = jobs(text)
    if not js:
        return None

    def below(j, seen):
        for n in js.get(j, {}).get("needs", []):
            if n not in seen:
                seen.add(n)
                below(n, seen)
        return seen

    return [j for j in js if PUSH_ONLY in below(j, set()) and not STATUS.search(js[j]["if"] or "")]


def check(path):
    bad = problems(open(path).read())
    if bad is None:
        print(f"check-skipped-needs: no job read from {path}", file=sys.stderr)
        return 1
    for j in bad:
        print(f"check-skipped-needs: job {j} needs {PUSH_ONLY} (push only) but its if: calls no status function, so pull requests skip it")
    return 3 if bad else 0


def self_test():
    good = "on: push\njobs:\n  gate:\n    if: github.event_name == 'push'\n  changes:\n    needs: gate\n    if: ${{ !cancelled() }}\n  web:\n    needs: changes\n    if: ${{ !cancelled() && !failure() && needs.changes.outputs.web == 'true' }}\n"
    cases = {
        "plain if": good.replace("${{ !cancelled() && !failure() && needs.changes.outputs.web == 'true' }}", "needs.changes.outputs.web == 'true'"),
        "no if": good.replace("    if: ${{ !cancelled() && !failure() && needs.changes.outputs.web == 'true' }}\n", ""),
        "list needs": good.replace("    needs: changes\n    if: ${{ !cancelled() && !failure() &&", "    needs:\n      - changes\n    if: ${{").replace("needs.changes.outputs.web == 'true' }}", "needs.changes.outputs.web == 'true' }}"),
    }
    if problems(good) != []:
        print("self-test: the good workflow failed", file=sys.stderr)
        return 1
    for label, text in cases.items():
        if not problems(text):
            print(f"self-test: {label} was not caught", file=sys.stderr)
            return 1
    print(f"check-skipped-needs self-test: all {len(cases)} plants caught")
    return 0


if __name__ == "__main__":
    sys.exit(self_test() if "--self-test" in sys.argv else check(sys.argv[1] if len(sys.argv) > 1 else WORKFLOW))
