import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Select } from "./Select";

const OPTIONS = [
  { value: "UG", label: "Uganda", keywords: "UG" },
  { value: "UA", label: "Ukraine", keywords: "UA" },
  { value: "GB", label: "United Kingdom", keywords: "GB" },
  { value: "US", label: "United States", keywords: "US" },
];

function setup(onValueChange = vi.fn()) {
  render(
    <Select
      searchable
      aria-label="Country"
      options={OPTIONS}
      value={undefined}
      onValueChange={onValueChange}
    />,
  );
  return onValueChange;
}

describe("Select searchable", () => {
  it("narrows the list as you type", async () => {
    setup();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.keyboard("united");
    expect(screen.getAllByRole("option").map((o) => o.textContent)).toEqual([
      "United Kingdom",
      "United States",
    ]);
  });

  it("picks the highlighted option with Enter after the arrow keys", async () => {
    const onValueChange = setup();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.keyboard("united{ArrowDown}{Enter}");
    expect(onValueChange).toHaveBeenCalledWith("US");
    expect(screen.queryByRole("listbox")).not.toBeInTheDocument();
  });

  it("picks the highlighted option with Space until a name is being typed", async () => {
    const onValueChange = setup();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.keyboard("{ArrowDown}{ArrowDown} ");
    expect(onValueChange).toHaveBeenCalledWith("UA");

    onValueChange.mockClear();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.keyboard("united k");
    expect(screen.getAllByRole("option")).toHaveLength(1);
    expect(onValueChange).not.toHaveBeenCalled();
  });

  it("never picks an option nobody reached: Enter and Space on a fresh list do nothing", async () => {
    const onValueChange = setup();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.keyboard("{Enter}");
    expect(onValueChange).not.toHaveBeenCalled();
    expect(screen.getByRole("listbox")).toBeInTheDocument();
    await userEvent.keyboard(" ");
    expect(onValueChange).not.toHaveBeenCalled();
    expect(screen.getByRole("combobox", { name: "Country" })).toHaveTextContent(
      "Select…",
    );
  });

  it("closes on Escape without picking", async () => {
    const onValueChange = setup();
    await userEvent.click(screen.getByRole("combobox", { name: "Country" }));
    await userEvent.keyboard("{Escape}");
    expect(onValueChange).not.toHaveBeenCalled();
    expect(screen.queryByRole("listbox")).not.toBeInTheDocument();
  });
});
