#!/usr/bin/env python3
"""Fails (exit 3) when a service under api/ has a project but no job in build-and-test.yml that runs its tests.

A directory api/<service> is a project when it holds requirements*.txt, pytest.ini or pyproject.toml (Python), go.mod (Go) or
package.json (TypeScript). It is covered when some job named "api/<service> ..." (or "api/<service>/<part> ...") has a step
that runs pytest, go test or an npm test script. Jobs are read as text, so the check needs no YAML library. Exit 3 on an
uncovered service, 1 when it read no service or no job. `--self-test` breaks a tree one way at a time and requires exit 3.
"""

import os
import re
import sys
import tempfile

WORKFLOW = ".github/workflows/build-and-test.yml"
MARKERS = re.compile(r"^(requirements.*\.txt|pytest\.ini|pyproject\.toml|go\.mod|package\.json)$")
TEST_RUN = re.compile(r"^\s*(?:- )?run:\s*.*\b(pytest|go test|npm (run )?test(:\w+)?)\b", re.M)
JOB_NAME = re.compile(r"^    name:\s*(api/[\w-]+)", re.M)


def services(root):
    base = os.path.join(root, "api")
    if not os.path.isdir(base):
        return []
    return sorted(
        d for d in os.listdir(base)
        if os.path.isdir(os.path.join(base, d)) and any(MARKERS.match(f) for f in os.listdir(os.path.join(base, d)))
    )


def covered(workflow_text):
    """The api/<service> names that have a job whose steps run tests."""
    blocks = re.split(r"^  (?=[\w-]+:\s*$)", workflow_text.split("\njobs:\n", 1)[-1], flags=re.M)
    names = set()
    for block in blocks:
        m = JOB_NAME.search(block)
        if m and TEST_RUN.search(block):
            names.add(m.group(1).split("/")[1])
    return names


def run(root, out=sys.stdout):
    found = services(root)
    try:
        with open(os.path.join(root, WORKFLOW), encoding="utf-8") as f:
            have = covered(f.read())
    except FileNotFoundError:
        have = set()
    if not found or not have:
        print(f"check-api-test-jobs: read {len(found)} services and {len(have)} test jobs; expected both", file=sys.stderr)
        return 1
    missing = [s for s in found if s not in have]
    for s in missing:
        print(f"api/{s} has a project but {WORKFLOW} has no job named \"api/{s} ...\" that runs its tests", file=sys.stderr)
    if missing:
        return 3
    print(f"check-api-test-jobs: {len(found)} services, each with a test job", file=out)
    return 0


WORKFLOW_OK = """name: ci
jobs:
  changes:
    name: changes
    steps:
      - run: echo
  alpha:
    name: api/alpha · lint + test
    steps:
      - name: Tests
        run: pytest
  beta:
    name: api/beta · test
    steps:
      - run: go test ./...
  gamma:
    name: api/gamma · test
    steps:
      - run: npm run test:coverage
"""


def build(root, workflow, layout):
    os.makedirs(os.path.join(root, ".github/workflows"))
    with open(os.path.join(root, WORKFLOW), "w", encoding="utf-8") as f:
        f.write(workflow)
    for service, marker in layout.items():
        os.makedirs(os.path.join(root, "api", service))
        open(os.path.join(root, "api", service, marker), "w").close()


def self_test():
    layout = {"alpha": "requirements.txt", "beta": "go.mod", "gamma": "package.json"}
    cases = [
        ("every service with a test job passes", WORKFLOW_OK, layout, 0),
        ("a Python service with no job fails", WORKFLOW_OK, {**layout, "delta": "requirements-dev.txt"}, 3),
        ("a Go service with no job fails", WORKFLOW_OK, {**layout, "delta": "go.mod"}, 3),
        ("a TypeScript service with no job fails", WORKFLOW_OK, {**layout, "delta": "package.json"}, 3),
        ("a job that only lints does not count", WORKFLOW_OK.replace("run: pytest", "run: ruff check ."), layout, 3),
        ("a directory with no project is ignored", WORKFLOW_OK, {**layout, "notes": "README.md"}, 0),
        ("no service reads nothing and breaks", WORKFLOW_OK, {}, 1),
        ("a workflow with no test job reads nothing and breaks", "name: ci\njobs:\n  a:\n    name: api/alpha · lint\n    steps:\n      - run: ruff check .\n", layout, 1),
    ]
    failed = 0
    for name, workflow, lay, want in cases:
        with tempfile.TemporaryDirectory() as root:
            build(root, workflow, lay)
            with open(os.devnull, "w") as sink:
                err_target = sys.stderr
                sys.stderr = sink
                try:
                    got = run(root, out=sink)
                finally:
                    sys.stderr = err_target
        ok = got == want
        failed += 0 if ok else 1
        print(f"{'ok  ' if ok else 'FAIL'} {name} (exit {got}, want {want})")
    print(f"check-api-test-jobs self-test: {len(cases)} cases, {failed} failed")
    return 3 if failed else 0


def main(argv):
    if argv[1:] == ["--self-test"]:
        return self_test()
    here = os.path.dirname(os.path.abspath(__file__))
    return run(argv[1] if len(argv) > 1 else os.path.dirname(here))


if __name__ == "__main__":
    sys.exit(main(sys.argv))
