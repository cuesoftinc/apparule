import { afterEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Settings } from "@/components/icons";
import { ProfileMenu } from "./ProfileMenu";

const entries = [{ label: "Settings", icon: Settings, onSelect: vi.fn() }];
const original = window.matchMedia;
const screenIs = (wide: boolean) => {
  window.matchMedia = ((query: string) => ({
    matches: wide && query.includes("min-width"),
    media: query,
    addEventListener: () => {},
    removeEventListener: () => {},
  })) as unknown as typeof window.matchMedia;
};
afterEach(() => {
  window.matchMedia = original;
});

describe("ProfileMenu", () => {
  it("drops down from the button on a wide screen", async () => {
    screenIs(true);
    render(<ProfileMenu title="Your Profile" entries={entries} />);
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    expect(screen.getByRole("menu", { name: "Your Profile" })).toBeVisible();
    // data-side is Radix's mark of a layer placed beside its button.
    expect(screen.getByRole("menu").closest("[data-side]")).not.toBeNull();
    await userEvent.click(screen.getByRole("menuitem", { name: "Settings" }));
    expect(entries[0]!.onSelect).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(screen.queryByRole("menu")).toBeNull());
  });

  it("rises as a sheet on a phone", async () => {
    screenIs(false);
    render(<ProfileMenu title="Your Profile" entries={entries} />);
    await userEvent.click(screen.getByRole("button", { name: "More" }));
    expect(screen.getByRole("dialog")).toBeVisible();
    expect(
      screen.queryByRole("menu")?.closest("[data-side]") ?? null,
    ).toBeNull();
  });
});
