#!/usr/bin/env python3
"""Fails (exit 3) when the routes api/common serves and the operations docs/api/openapi.yaml documents differ.

Reads every route pattern ("GET /api/v1/me") written as a string in api/common/internal/router/*.go (tests left out)
and every method under paths: in docs/api/openapi.yaml, and prints each pattern that only one side has. The few
operations one side legitimately lacks are listed in ROUTER_ONLY and SPEC_ONLY with their reason; an entry that no
longer applies fails the check too, so the lists cannot go stale. Exit 1 means the check could not read its input.

    scripts/check-api-contract.py [repo root]
    scripts/check-api-contract.py --self-test
"""

import glob
import os
import re
import sys
import tempfile

METHODS = ("GET", "POST", "PUT", "PATCH", "DELETE")
ROUTE = re.compile(r'"(%s) (/[^"\s]*)"' % "|".join(METHODS))
PATH_KEY = re.compile(r'^  ["\']?(/[^"\'\s:]*)["\']?:\s*(#.*)?$')
METHOD_KEY = re.compile(r'^    ["\']?(get|post|put|patch|delete)["\']?:')

# A route the spec leaves out, matched by prefix: the part of the surface that is not for API callers.
ROUTER_ONLY_PREFIXES = {
    "/internal/": "service-to-service calls signed by an OIDC token or the service account, never a user session",
}
# An operation the spec has that the router does not serve under that exact pattern.
SPEC_ONLY = {
    "POST /api/v1/uploads": "served by api/uploads with an upload ticket, not by api/common",
    "GET /api/v1/events/{id}.ics": "the calendar file is the same route as GET /api/v1/events/{id}",
}


def router_ops(root):
    ops = set()
    files = sorted(glob.glob(os.path.join(root, "api/common/internal/router/*.go")))
    for path in files:
        if path.endswith("_test.go"):
            continue
        with open(path, encoding="utf-8") as fh:
            for method, pattern in ROUTE.findall(fh.read()):
                ops.add(f"{method} {pattern.replace('...}', '}')}")
    return ops


def spec_ops(root):
    ops = set()
    path = None
    in_paths = False
    with open(os.path.join(root, "docs/api/openapi.yaml"), encoding="utf-8") as fh:
        for line in fh:
            if line.startswith("#") or not line.strip():
                continue
            if re.match(r"^\S", line):
                in_paths = line.startswith("paths:")
                path = None
                continue
            if not in_paths:
                continue
            m = PATH_KEY.match(line)
            if m:
                path = m.group(1)
                continue
            m = METHOD_KEY.match(line)
            if m and path:
                ops.add(f"{m.group(1).upper()} {path}")
    return ops


def compare(router, spec):
    """Returns the findings: lines naming each difference, and each stale list entry."""
    findings = []
    for op in sorted(router - spec, key=lambda o: (o.split(" ", 1)[1], o)):
        pattern = op.split(" ", 1)[1]
        if any(pattern.startswith(prefix) for prefix in ROUTER_ONLY_PREFIXES):
            continue
        findings.append(f"{op}: served by the router, not documented in docs/api/openapi.yaml")
    for op in sorted(spec - router, key=lambda o: (o.split(" ", 1)[1], o)):
        if op in SPEC_ONLY:
            continue
        findings.append(f"{op}: documented in docs/api/openapi.yaml, not served by the router")
    for prefix in ROUTER_ONLY_PREFIXES:
        if not any(op.split(" ", 1)[1].startswith(prefix) for op in router):
            findings.append(f"ROUTER_ONLY prefix {prefix} matches no route: remove it from scripts/check-api-contract.py")
        if any(op.split(" ", 1)[1].startswith(prefix) for op in spec):
            findings.append(f"ROUTER_ONLY prefix {prefix} is documented in the spec: remove it from scripts/check-api-contract.py")
    for op in SPEC_ONLY:
        if op not in spec:
            findings.append(f"SPEC_ONLY {op} is not in the spec: remove it from scripts/check-api-contract.py")
        if op in router:
            findings.append(f"SPEC_ONLY {op} is served by the router: remove it from scripts/check-api-contract.py")
    return findings


def duplicate_paths(root):
    """Paths the spec lists twice: a YAML parser refuses the file and the API reference page goes blank."""
    seen, dup, in_paths = set(), [], False
    with open(os.path.join(root, "docs/api/openapi.yaml"), encoding="utf-8") as fh:
        for line in fh:
            if re.match(r"^\S", line):
                in_paths = line.startswith("paths:")
                continue
            m = PATH_KEY.match(line) if in_paths else None
            if m:
                if m.group(1) in seen:
                    dup.append(m.group(1))
                seen.add(m.group(1))
    return dup


def run(root, out=sys.stdout):
    try:
        router = router_ops(root)
        spec = spec_ops(root)
    except OSError as err:
        print(f"check-api-contract: cannot read {err.filename or root}: {err.strerror}", file=sys.stderr)
        return 1
    if not router or not spec:
        print(f"check-api-contract: read {len(router)} router routes and {len(spec)} spec operations; one side is empty", file=sys.stderr)
        return 1
    findings = compare(router, spec)
    findings += [f"{path}: listed twice in docs/api/openapi.yaml" for path in duplicate_paths(root)]
    for line in findings:
        print(line, file=out)
    print(f"check-api-contract: {len(router)} router routes, {len(spec)} spec operations, {len(findings)} findings", file=out)
    return 3 if findings else 0


# The self-test builds a tree, requires the check to pass on it, then breaks it one way at a time and requires exit 3.
ROUTER_GO = """package router

func apiRoutes() map[string]int {
	return map[string]int{
		"GET /api/v1/me":          1,
		"PATCH /api/v1/me":        2,
		"GET /api/v1/posts/{id}":  3,
		"POST /api/v1/posts/{id}": 4,
	}
}
func sso(root R) {
	root.HandleFunc("GET /health", nil)
	root.Handle("POST /internal/settle", nil)
}
"""
SPEC_YAML = """openapi: 3.1.0
info:
  title: Fixture
paths:
  /health:
    get: { summary: probe }
  /api/v1/me:
    get:
      summary: me
    patch:
      summary: update me
  /api/v1/posts/{id}:
    get: { summary: post }
    post: { summary: act }
  /api/v1/uploads:
    post: { summary: served by api/uploads }
  /api/v1/events/{id}.ics:
    get: { summary: calendar }
components:
  schemas:
    Thing:
      type: object
"""


def build(root, router_go, spec_yaml):
    os.makedirs(os.path.join(root, "api/common/internal/router"), exist_ok=True)
    os.makedirs(os.path.join(root, "docs/api"), exist_ok=True)
    with open(os.path.join(root, "api/common/internal/router/router.go"), "w", encoding="utf-8") as fh:
        fh.write(router_go)
    with open(os.path.join(root, "docs/api/openapi.yaml"), "w", encoding="utf-8") as fh:
        fh.write(spec_yaml)


def self_test():
    spec_ok = SPEC_YAML
    router_ok = ROUTER_GO
    cases = [
        ("a matching tree passes", router_ok, spec_ok, 0),
        (
            "a comment at the left edge between paths does not hide the paths after it",
            router_ok,
            spec_ok.replace("  /api/v1/me:", "# a note between two paths\n\n  /api/v1/me:"),
            0,
        ),
        (
            "a route the spec lacks fails",
            router_ok.replace('"POST /api/v1/posts/{id}": 4,', '"POST /api/v1/posts/{id}": 4,\n\t\t"DELETE /api/v1/posts/{id}": 5,'),
            spec_ok,
            3,
        ),
        ("an operation the router lacks fails", router_ok.replace('\t\t"PATCH /api/v1/me":        2,\n', ""), spec_ok, 3),
        ("a changed method fails", router_ok.replace('"POST /api/v1/posts/{id}"', '"PUT /api/v1/posts/{id}"'), spec_ok, 3),
        ("a renamed path parameter fails", router_ok.replace("/posts/{id}", "/posts/{post}"), spec_ok, 3),
        ("a stale spec-only entry fails", router_ok, spec_ok.replace("  /api/v1/uploads:\n    post: { summary: served by api/uploads }\n", ""), 3),
        ("a documented internal route fails", router_ok, spec_ok.replace("components:", "  /internal/settle:\n    post: { summary: settle }\ncomponents:"), 3),
        ("a stale internal prefix fails", router_ok.replace('\troot.Handle("POST /internal/settle", nil)\n', ""), spec_ok, 3),
        ("an empty router reads nothing and breaks", "package router\n", spec_ok, 1),
        ("an empty spec reads nothing and breaks", router_ok, "openapi: 3.1.0\npaths:\ncomponents:\n", 1),
    ]
    failed = 0
    for name, router_go, spec_yaml, want in cases:
        with tempfile.TemporaryDirectory() as root:
            build(root, router_go, spec_yaml)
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
    print(f"check-api-contract self-test: {len(cases)} cases, {failed} failed")
    return 3 if failed else 0


def main(argv):
    if argv[1:] == ["--self-test"]:
        return self_test()
    here = os.path.dirname(os.path.abspath(__file__))
    root = argv[1] if len(argv) > 1 else os.path.dirname(here)
    return run(root)


if __name__ == "__main__":
    sys.exit(main(sys.argv))
