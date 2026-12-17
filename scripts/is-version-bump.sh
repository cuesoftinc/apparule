#!/usr/bin/env bash
# Reads a unified diff on stdin and exits 0 only when it is a version bump and nothing else: every changed file is
# CHANGELOG.md, a package.json, a package-lock.json, deploy/helm/Chart.yaml, mobile/flutter/pubspec.yaml or a pyproject.toml,
# and outside CHANGELOG.md every added or removed line is a version line. A dependency change in a lock file carries
# resolved and integrity lines, so it is never a bump. Anything unreadable, empty or unexpected exits 1 (run everything).
# The diff is `git diff` output, or per-file `diff --git` headers followed by a pull request files API patch.
set -uo pipefail
semver='[0-9]+\.[0-9]+\.[0-9]+([-+][0-9A-Za-z.+-]+)?'
awk -v semver="$semver" '
function fail(why) { print "not a version bump: " why > "/dev/stderr"; bad = 1; exit 1 }
function base(p,   n, a) { n = split(p, a, "/"); return a[n] }
function allowed(p,   b) {
  b = base(p)
  return p == "CHANGELOG.md" || b == "package.json" || b == "package-lock.json" || b == "pyproject.toml" \
    || p == "deploy/helm/Chart.yaml" || p == "mobile/flutter/pubspec.yaml"
}
function versionline(file, line,   b) {
  b = base(file)
  if (b == "package.json" || b == "package-lock.json") return line ~ ("^[ \t]*\"version\": \"" semver "\",?$")
  if (file == "deploy/helm/Chart.yaml") return line ~ ("^(version|appVersion): *[\"\x27]?" semver "[\"\x27]?$")
  if (file == "mobile/flutter/pubspec.yaml") return line ~ ("^version: *" semver "$")
  if (b == "pyproject.toml") return line ~ ("^version = \"" semver "\"$")
  return 0
}
/^diff --git / {
  inhunk = 0; files++
  rest = substr($0, 12)
  if (rest !~ /^a\/.* b\/.*$/) fail("unreadable header " $0)
  # Both sides must be allowed paths; split on the " b/" that follows an allowed a-path.
  n = split(rest, parts, " b/")
  a = substr(parts[1], 3); b = parts[n]
  if (!allowed(a) || !allowed(b)) fail(a " / " b " is not an allowed file")
  file = b
  next
}
/^(new file|deleted file|rename|copy|similarity|dissimilarity|Binary files|GIT binary patch)/ { if (!inhunk) fail($0) }
/^@@/ { if (!files) fail("hunk before a file"); inhunk = 1; next }
inhunk && /^[+-]/ {
  line = substr($0, 2)
  if (file == "CHANGELOG.md") next
  if (!versionline(file, line)) fail(file ": " $0)
  changed++
  next
}
END { if (!bad && files > 0) exit 0; if (!bad) print "not a version bump: empty diff" > "/dev/stderr"; exit 1 }
'
