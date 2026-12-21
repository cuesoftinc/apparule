import { describe, expect, it } from "vitest";
import { render, screen } from "@testing-library/react";
import { MenuItem, Popover } from "./Popover";

describe("Popover / MenuItem (§8.2b)", () => {
  it("destructive items carry the error tone", () => {
    render(
      <Popover defaultOpen trigger={<button>⋯</button>}>
        <MenuItem label="Report post" destructive />
      </Popover>,
    );
    expect(
      screen.getByRole("menuitem", { name: "Report post" }),
    ).toHaveAttribute("data-destructive", "true");
  });
});
