import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Button } from "./Button";

describe("Button (§8.2)", () => {
  it.each([
    "primary",
    "secondary",
    "tonal",
    "destructive",
    "quietDanger",
  ] as const)("%s changes on hover", (kind) => {
    render(<Button kind={kind}>Go</Button>);
    expect(screen.getByRole("button").className).toMatch(/hover:/);
  });

  it("quiet-danger is the danger-ladder row rung: quiet chrome + error label", () => {
    render(<Button kind="quietDanger">Delete all</Button>);
    const button = screen.getByRole("button");
    // quiet chrome (border + elevated bg), error-toned label — Figma 501:2
    expect(button.className).toContain("border-border");
    expect(button.className).toContain("bg-bg-elev");
    expect(button.className).toContain("text-error");
  });

  it("loading state disables the button and shows a spinner", () => {
    render(<Button loading>Pay</Button>);
    const button = screen.getByRole("button");
    expect(button).toBeDisabled();
    expect(button).toHaveAttribute("aria-busy", "true");
    expect(screen.getByLabelText("Loading")).toBeInTheDocument();
  });

  it("disabled state blocks clicks", async () => {
    const onClick = vi.fn();
    render(
      <Button disabled onClick={onClick}>
        Nope
      </Button>,
    );
    await userEvent.click(screen.getByRole("button"));
    expect(onClick).not.toHaveBeenCalled();
  });
});
