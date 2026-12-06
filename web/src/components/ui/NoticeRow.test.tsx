import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { NoticeRow } from "./NoticeRow";

describe("NoticeRow (Figma Banner Row)", () => {
  it("renders the title and the line", () => {
    render(
      <NoticeRow icon="bell" title="Quote received" line="Pay in Apparule." />,
    );
    expect(screen.getByText("Quote received")).toBeInTheDocument();
    expect(screen.getByText("Pay in Apparule.")).toBeInTheDocument();
    expect(screen.getByRole("status")).toBeInTheDocument();
  });

  it("an alert announces itself and takes the error tone", () => {
    const { container } = render(
      <NoticeRow
        icon="alert"
        tone="error"
        role="alert"
        title="Couldn't send"
      />,
    );
    expect(screen.getByRole("alert")).toBeInTheDocument();
    expect(container.querySelector("svg")?.getAttribute("class")).toContain(
      "text-error",
    );
  });

  it("glyph colour defaults by icon", () => {
    const { container, rerender } = render(
      <NoticeRow icon="check" title="Paid" />,
    );
    expect(container.querySelector("svg")?.getAttribute("class")).toContain(
      "text-success",
    );
    rerender(<NoticeRow icon="bell" title="Paid" />);
    expect(container.querySelector("svg")?.getAttribute("class")).toContain(
      "text-accent",
    );
  });
});
