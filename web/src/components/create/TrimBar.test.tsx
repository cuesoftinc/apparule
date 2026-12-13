import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { TrimBar } from "./TrimBar";

function setup(trim = { startMs: 0, endMs: 20_000 }) {
  const onChange = vi.fn();
  render(
    <TrimBar
      clipMs={30_000}
      trim={trim}
      frames={["a", "b", "c"]}
      minMs={3_000}
      maxMs={90_000}
      onChange={onChange}
    />,
  );
  return onChange;
}

describe("TrimBar", () => {
  it("names the kept length", () => {
    setup();
    expect(screen.getByText("20 s selected")).toBeInTheDocument();
  });

  it("two sliders with the clip's seconds", () => {
    setup();
    expect(screen.getByRole("slider", { name: "Trim start" })).toHaveAttribute(
      "aria-valuenow",
      "0",
    );
    expect(screen.getByRole("slider", { name: "Trim end" })).toHaveAttribute(
      "aria-valuenow",
      "20",
    );
  });

  it("arrow keys move an edge", async () => {
    const onChange = setup();
    screen.getByRole("slider", { name: "Trim end" }).focus();
    await userEvent.keyboard("{ArrowRight}");
    const next = onChange.mock.calls.at(-1)![0];
    expect(next.endMs).toBeGreaterThan(20_000);
    expect(next.startMs).toBe(0);
  });

  it("the start never passes the minimum length before the end", async () => {
    const onChange = setup({ startMs: 0, endMs: 3_000 });
    screen.getByRole("slider", { name: "Trim start" }).focus();
    await userEvent.keyboard("{ArrowRight}");
    expect(onChange.mock.calls.at(-1)![0].startMs).toBe(0);
  });

  it("Home and End jump an edge to the ends", async () => {
    const onChange = setup({ startMs: 5_000, endMs: 20_000 });
    screen.getByRole("slider", { name: "Trim start" }).focus();
    await userEvent.keyboard("{Home}");
    expect(onChange.mock.calls.at(-1)![0].startMs).toBe(0);
  });
});
