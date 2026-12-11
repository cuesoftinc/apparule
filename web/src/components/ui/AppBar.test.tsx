import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { AppBar } from "./AppBar";

describe("AppBar (§8.2b)", () => {
  it("root: wordmark + trailing action slot, no back chevron", () => {
    render(
      <AppBar
        title="Apparule"
        trailing={<button type="button">Bell</button>}
      />,
    );
    expect(screen.getByRole("img", { name: "Apparule" })).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Bell" })).toBeInTheDocument();
    expect(
      screen.queryByRole("button", { name: "Back" }),
    ).not.toBeInTheDocument();
  });

  it("sub: chevron-left fires onBack", async () => {
    const onBack = vi.fn();
    render(<AppBar kind="sub" title="Order #APR-1042" onBack={onBack} />);
    await userEvent.click(screen.getByRole("button", { name: "Back" }));
    expect(onBack).toHaveBeenCalledOnce();
  });

});
