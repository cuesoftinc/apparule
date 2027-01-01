import { fireEvent, render, screen } from "@testing-library/react";
import { beforeEach, describe, expect, it } from "vitest";
import { TermsNotice } from "./TermsNotice";

describe("TermsNotice", () => {
  beforeEach(() => localStorage.clear());

  it("opens the full text without JavaScript and links to the terms", () => {
    render(<TermsNotice />);
    const details = screen.getByText("Details").closest("details");
    expect(details?.textContent).toContain("we refund it in full");
    for (const link of screen.getAllByRole("link", { name: "Read the terms" }))
      expect(link).toHaveAttribute(
        "href",
        "https://terms.cuesoft.io/apparule/",
      );
  });

  it("stays closed once it is closed", () => {
    render(<TermsNotice />);
    fireEvent.click(screen.getByRole("button", { name: "Close" }));
    expect(screen.queryByTestId("terms-notice")).toBeNull();
    expect(localStorage.getItem("apparule.terms-2027-01-25")).toBe("1");
  });
});
