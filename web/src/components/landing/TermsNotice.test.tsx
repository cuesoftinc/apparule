import { fireEvent, render, screen } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { TermsNotice } from "./TermsNotice";

describe("TermsNotice", () => {
  beforeEach(() => {
    localStorage.clear();
    vi.useFakeTimers({ toFake: ["Date"], now: Date.UTC(2027, 0, 10) });
  });
  afterEach(() => vi.useRealTimers());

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

  // A visitor who comes from another page of the site: the script in it doesn't run there.
  it("stays away without its script, once closed and from the day on", () => {
    localStorage.setItem("apparule.terms-2027-01-25", "1");
    const { unmount } = render(<TermsNotice />);
    expect(screen.queryByTestId("terms-notice")).toBeNull();
    unmount();
    localStorage.clear();
    vi.setSystemTime(Date.UTC(2027, 0, 24, 23));
    render(<TermsNotice />);
    expect(screen.queryByTestId("terms-notice")).toBeNull();
  });
});
