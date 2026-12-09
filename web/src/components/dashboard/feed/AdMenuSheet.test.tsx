// The sponsored-post menu: Why You See This Ad, Hide This Ad, Report Ad.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ToastProvider } from "../toast-context";
import { AdMenuSheet } from "./AdMenuSheet";

const why = vi.fn();
const hide = vi.fn();
vi.mock("@/models/repositories/ads-repo", () => ({
  adsRepo: {
    why: (...a: unknown[]) => why(...a),
    hide: (...a: unknown[]) => hide(...a),
  },
}));
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: { fileReport: vi.fn(), block: vi.fn() },
}));

const target = { serveId: "serve-1", advertiser: "Atelier Zainab" };

function show(onHidden = vi.fn(), onOpenChange = vi.fn()) {
  render(
    <ToastProvider>
      <AdMenuSheet
        target={target}
        onOpenChange={onOpenChange}
        onHidden={onHidden}
      />
    </ToastProvider>,
  );
  return { onHidden, onOpenChange };
}

beforeEach(() => vi.clearAllMocks());

describe("AdMenuSheet", () => {
  it("offers the three choices", () => {
    show();
    expect(screen.getAllByRole("menuitem").map((i) => i.textContent)).toEqual([
      "Why Am I Seeing This",
      "Hide This Ad",
      "Report Ad",
    ]);
  });

  it("Why shows the advertiser and the plain reasons", async () => {
    why.mockResolvedValue({ reasons: ["You follow similar designers."] });
    show();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Why Am I Seeing This" }),
    );
    expect(why).toHaveBeenCalledWith("serve-1");
    expect(
      await screen.findByText("You follow similar designers."),
    ).toBeTruthy();
    expect(screen.getByText("Atelier Zainab")).toBeTruthy();
  });

  it("Hide tells the engine and takes the card out of the list", async () => {
    hide.mockResolvedValue(undefined);
    const { onHidden } = show();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Hide This Ad" }),
    );
    expect(hide).toHaveBeenCalledWith("serve-1");
    await vi.waitFor(() => expect(onHidden).toHaveBeenCalledWith("serve-1"));
  });

  it("a failed hide leaves the card and says so", async () => {
    hide.mockRejectedValue(new Error("down"));
    const { onHidden } = show();
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Hide This Ad" }),
    );
    expect(
      await screen.findByText("Could not hide this ad. Try again."),
    ).toBeTruthy();
    expect(onHidden).not.toHaveBeenCalled();
  });
});
