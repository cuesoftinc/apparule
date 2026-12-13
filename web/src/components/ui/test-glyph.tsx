import { render } from "@testing-library/react";
import type { IconComponent } from "@/components/icons";
import { expect } from "vitest";

// A glyph is its svg shapes; two svgs with the same shapes draw the same icon.
const shapes = (svg: Element) =>
  Array.from(svg.children)
    .map(
      (child) =>
        child.tagName +
        Array.from(child.attributes)
          .map((a) => `${a.name}=${a.value}`)
          .sort()
          .join(";"),
    )
    .join("|");

export function glyphShapes(Icon: IconComponent): string {
  const { container, unmount } = render(<Icon />);
  const svg = container.querySelector("svg");
  const out = svg ? shapes(svg) : "";
  unmount();
  return out;
}

/** Fails unless some svg under `root` draws `Icon`. */
export function expectGlyph(root: ParentNode, Icon: IconComponent) {
  const want = glyphShapes(Icon);
  expect(want).not.toBe("");
  const found = Array.from(root.querySelectorAll("svg")).some(
    (svg) => shapes(svg) === want,
  );
  expect(found, `no svg draws ${Icon.displayName ?? "the icon"}`).toBe(true);
}

/** Fails if an svg under `root` draws `Icon`. */
export function expectNoGlyph(root: ParentNode, Icon: IconComponent) {
  const want = glyphShapes(Icon);
  const found = Array.from(root.querySelectorAll("svg")).some(
    (svg) => shapes(svg) === want,
  );
  expect(found, `an svg draws ${Icon.displayName ?? "the icon"}`).toBe(false);
}
