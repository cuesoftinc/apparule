// The fashion week card offers View Shows only when the week has a runway or
// an event: a week counted "0 runways · 0 events" leads to nothing, on the
// card in a list as in the week pane.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import { week } from "./fixtures";
import { FashionWeekCard } from "./live-parts";

vi.mock("next/image", () => ({
  default: (props: { alt: string }) => <span aria-label={props.alt} />,
}));

describe("FashionWeekCard", () => {
  it("a linked week with shows offers View Shows", () => {
    render(<FashionWeekCard week={week()} href="/dashboard/fashion-weeks/x" />);
    expect(screen.getByText("View Shows")).toBeInTheDocument();
  });

  it("a week with no runway and no event offers no View Shows", () => {
    render(
      <FashionWeekCard
        week={week({ runway_count: 0, event_count: 0 })}
        href="/dashboard/fashion-weeks/x"
      />,
    );
    expect(screen.getByText("0 runways · 0 events")).toBeInTheDocument();
    expect(screen.queryByText("View Shows")).toBeNull();
  });

  it("nor does the pane's button form", () => {
    render(
      <FashionWeekCard
        week={week({ runway_count: 0, event_count: 0 })}
        onShowRunways={() => undefined}
      />,
    );
    expect(screen.queryByRole("button", { name: /view shows/i })).toBeNull();
  });
});
