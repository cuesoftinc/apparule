"""The uploads gateway's seccomp profile: Docker's default profile plus the five
calls bubblewrap needs to start the video sandbox, and nothing else.

    python3 scripts/seccomp-profile.py write <profile.json>   rebuild the file
    python3 scripts/seccomp-profile.py check <profile.json>   fail unless the file is what `write` builds

Both fetch the default profile from the pinned moby/profiles commit
(`make seccomp-profile`, `make check-seccomp-profile`).
"""

import difflib
import json
import sys
import urllib.request

# The moby/profiles commit the default profile is taken from.
REF = "9ee3204f0d0cfa19ca2c6a7b0fcf5a2b353954ae"
URL = f"https://raw.githubusercontent.com/moby/profiles/{REF}/seccomp/default.json"
# Each of the five is needed: bubblewrap fails to start without any one of them
# (clone and unshare make the user namespace; mount, pivot_root and umount2 build
# and enter its root). Nothing else is added.
BWRAP_CALLS = ("clone", "mount", "pivot_root", "umount2", "unshare")
COMMENT = "Added to Docker's default profile: what bubblewrap needs to create a user namespace and build its root (see api/uploads/README.md)."


def build(default: dict) -> dict:
    out = json.loads(json.dumps(default))
    out["syscalls"].append({"names": list(BWRAP_CALLS), "action": "SCMP_ACT_ALLOW", "comment": COMMENT})
    return out


def render() -> str:
    with urllib.request.urlopen(URL, timeout=30) as response:  # noqa: S310 (a pinned https URL)
        default = json.loads(response.read())
    return json.dumps(build(default), indent=2) + "\n"


def main(argv: list[str]) -> int:
    mode, path = argv
    built = render()
    if mode == "write":
        with open(path, "w", encoding="utf-8") as handle:
            handle.write(built)
        return 0
    with open(path, encoding="utf-8") as handle:
        have = handle.read()
    if have == built:
        return 0
    sys.stdout.writelines(difflib.unified_diff(have.splitlines(True), built.splitlines(True), path, "built"))
    return 3


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
