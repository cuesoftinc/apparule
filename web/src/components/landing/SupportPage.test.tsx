// The support page: the Apparule Terms' own contact line, the deletion page and the legal pages.
import { describe, expect, it } from "vitest";
import { screen } from "@testing-library/react";
import { render } from "./test-render";
import {
  DELETE_ACCOUNT_PATH,
  SUPPORT_EMAIL,
  SUPPORT_PHONES,
} from "@/lib/support";
import { SupportPage } from "./SupportPage";
import { SUPPORT_PAGE } from "./public-pages-content";

describe("Apparule Support", () => {
  it("names Apparule and Cuesoft in its one heading", () => {
    render(<SupportPage />);
    expect(
      screen.getByRole("heading", { level: 1, name: SUPPORT_PAGE.title }),
    ).toBeInTheDocument();
    expect(document.body.textContent).toContain("Cuesoft Inc.");
  });

  it("links the support email and every phone line", () => {
    render(<SupportPage />);
    expect(screen.getByRole("link", { name: SUPPORT_EMAIL })).toHaveAttribute(
      "href",
      `mailto:${SUPPORT_EMAIL}`,
    );
    for (const phone of SUPPORT_PHONES)
      expect(screen.getByRole("link", { name: phone })).toHaveAttribute(
        "href",
        expect.stringMatching(/^tel:\+\d+$/),
      );
  });

  it("links the deletion page", () => {
    render(<SupportPage />);
    expect(
      screen.getByRole("link", { name: /Delete Your Account/ }),
    ).toHaveAttribute("href", DELETE_ACCOUNT_PATH);
  });
});
