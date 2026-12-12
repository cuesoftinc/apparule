// A public page's nav and footer lead to the home page's sections: no anchor
// points at a section of the support or deletion page that is not there.
import { describe, expect, it } from "vitest";
import { render } from "@testing-library/react";
import { DeleteAccountPage } from "./DeleteAccountPage";
import { SupportPage } from "./SupportPage";

describe.each([
  ["Support", SupportPage],
  ["Delete Account", DeleteAccountPage],
])("the %s page's anchors", (_, Page) => {
  it.each(["nav", "footer"])("lead home from the %s", (part) => {
    const { container } = render(<Page />);
    const root = container.querySelector(part);
    expect(root, part).not.toBeNull();
    const hrefs = [...(root?.querySelectorAll("a[href*='#']") ?? [])]
      .map((a) => a.getAttribute("href") ?? "")
      .filter((href) => !href.startsWith("/child-safety"));
    expect(hrefs.length, `${part} anchors`).toBeGreaterThan(0);
    for (const href of hrefs) expect(href, part).toMatch(/^\/#[a-z-]+$/);
  });
});
