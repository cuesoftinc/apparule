import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { YouShortcuts, YouShortcutsSkeleton } from "./YouShortcuts";

describe("YouShortcuts (R15)", () => {
  it("a shopper gets Orders, Saved and Try-On Vault", async () => {
    const onSaved = vi.fn();
    render(<YouShortcuts designer={false} onSaved={onSaved} />);
    expect(screen.getByRole("link", { name: "Orders" })).toHaveAttribute(
      "href",
      "/dashboard/orders",
    );
    expect(screen.getByRole("link", { name: "Try-On Vault" })).toHaveAttribute(
      "href",
      "/dashboard/vault",
    );
    expect(screen.queryByRole("link", { name: "Studio" })).toBeNull();
    await userEvent.click(screen.getByRole("button", { name: "Saved" }));
    expect(onSaved).toHaveBeenCalled();
  });

  it("a designer gets Studio instead of Saved", () => {
    render(<YouShortcuts designer onSaved={() => {}} />);
    expect(screen.getByRole("link", { name: "Studio" })).toHaveAttribute(
      "href",
      "/dashboard/studio",
    );
    expect(screen.queryByRole("button", { name: "Saved" })).toBeNull();
  });

  it("the skeleton draws the row's pills", () => {
    render(<YouShortcutsSkeleton />);
    expect(screen.getByTestId("you-shortcuts-skeleton").children).toHaveLength(
      3,
    );
  });
});
