"""The Apparule email layout, read from the folder api/common owns (contract/email): the HTML shell, the plain-text twin,
the brand lines and the design tokens. api/common/contract/email/render.go draws the same files, and golden/ holds what
both must render from fixtures.json. The Mustache subset below is the twin of that package's mustache.go.
"""

import json
import re
from pathlib import Path

_TAG = re.compile(r"\{\{\{\s*([^{}]+?)\s*\}\}\}|\{\{([#^/]?)\s*([^{}]+?)\s*\}\}")
_ESCAPES = {"&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;"}


def _parse(src: str) -> list:
    root: list = []
    stack = [("", root)]
    pos = 0
    for m in _TAG.finditer(src):
        kids = stack[-1][1]
        if m.start() > pos:
            kids.append(("text", src[pos : m.start()]))
        pos = m.end()
        if m.group(1) is not None:
            kids.append(("raw", m.group(1)))
            continue
        sigil, name = m.group(2), m.group(3)
        if sigil == "":
            kids.append(("var", name))
        elif sigil in "#^":
            node: list = []
            kids.append(("section" if sigil == "#" else "inverted", name, node))
            stack.append((name, node))
        else:
            if len(stack) == 1 or stack[-1][0] != name:
                raise ValueError(f"email: unexpected {{{{/{name}}}}}")
            stack.pop()
    if len(stack) != 1:
        raise ValueError(f"email: section {{{{#{stack[-1][0]}}}}} is not closed")
    if pos < len(src):
        root.append(("text", src[pos:]))
    return root


def _lookup(frames: list, name: str):
    if name == ".":
        return frames[-1][0]
    first, *rest = name.split(".")
    for value, flags in reversed(frames):
        if first in flags:
            return flags[first]
        if not isinstance(value, dict) or first not in value:
            continue
        cur = value[first]
        for part in rest:
            if not isinstance(cur, dict):
                return None
            cur = cur.get(part)
        return cur
    return None


def _truthy(value) -> bool:
    if value is None or value is False:
        return False
    if isinstance(value, str | list):
        return len(value) > 0
    return True


def _render(nodes: list, frames: list, escape: bool, out: list) -> None:
    for node in nodes:
        kind = node[0]
        if kind == "text":
            out.append(node[1])
        elif kind in ("var", "raw"):
            value = _lookup(frames, node[1])
            s = value if isinstance(value, str) else ""
            if escape and kind == "var":
                s = "".join(_ESCAPES.get(c, c) for c in s)
            out.append(s)
        elif kind == "section":
            value = _lookup(frames, node[1])
            if isinstance(value, list):
                for i, item in enumerate(value):
                    _render(node[2], [*frames, (item, {"_first": i == 0, "_last": i == len(value) - 1})], escape, out)
            elif _truthy(value):
                _render(node[2], [*frames, (value, {})], escape, out)
        elif not _truthy(_lookup(frames, node[1])):
            _render(node[2], frames, escape, out)


class Layout:
    def __init__(self, contract_dir: str | Path):
        folder = Path(contract_dir) / "email"
        self._html = _parse((folder / "layout.html.mustache").read_text(encoding="utf-8"))
        self._text = _parse((folder / "layout.txt.mustache").read_text(encoding="utf-8"))
        self._brand = json.loads((folder / "brand.json").read_text(encoding="utf-8"))

    def render(self, slots: dict) -> tuple[str, str]:
        """Draws the slots as the HTML part and the plain-text part."""
        self._validate(slots)
        root = {"brand": self._brand, "light": self._brand["light"], "dark": self._brand["dark"], **slots}
        html: list[str] = []
        text: list[str] = []
        _render(self._html, [(root, {})], True, html)
        _render(self._text, [(root, {})], False, text)
        return "".join(html), "".join(text)

    @staticmethod
    def _validate(slots: dict) -> None:
        if not slots.get("title") or not slots.get("headline"):
            raise ValueError("email: title and headline are required")
        code = slots.get("code")
        if code is not None and not code.get("value"):
            raise ValueError("email: a code needs a value")
        button = slots.get("button")
        if button is not None and (not button.get("label") or not str(button.get("href", "")).startswith(("https://", "http://"))):
            raise ValueError("email: a button needs a label and an http or https link")
