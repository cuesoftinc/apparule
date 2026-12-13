// Account Roles pane: Organiser needs 18 and over, Model is open to everyone.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { push } from "./settings-test-utils";

const get = vi.fn();
const enable = vi.fn();
const disable = vi.fn();
vi.mock("@/models/repositories/roles-repo", () => ({
  rolesRepo: {
    get: (...a: unknown[]) => get(...a),
    enable: (...a: unknown[]) => enable(...a),
    disable: (...a: unknown[]) => disable(...a),
  },
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace: vi.fn(), back: vi.fn() }),
}));

import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { RolesPane } from "./RolesPane";

beforeEach(() => {
  get.mockReset();
  enable.mockReset();
  disable.mockReset();
});

describe("RolesPane", () => {
  it("turns Model on and links to the portfolio", async () => {
    get.mockResolvedValue({ roles: [], age_band: "18_plus" });
    enable.mockResolvedValue({ roles: ["model"] });
    render(<RolesPane />);
    const model = await screen.findByRole("switch", { name: "Model" });
    expect(model).toHaveAttribute("aria-checked", "false");
    await userEvent.click(model);
    expect(enable).toHaveBeenCalledWith("model");
    await waitFor(() => expect(model).toHaveAttribute("aria-checked", "true"));
    expect(
      screen.getByRole("link", { name: "Edit your portfolio" }),
    ).toHaveAttribute("href", "/dashboard/models/edit");
  });

  it("keeps Organiser off for a 13 to 17 account and says why quietly", async () => {
    get.mockResolvedValue({ roles: [], age_band: "13_17" });
    render(<RolesPane />);
    const organiser = await screen.findByRole("switch", { name: "Organiser" });
    expect(organiser).toBeDisabled();
    expect(
      screen.getByText("Organiser accounts are for people aged 18 and over."),
    ).toBeInTheDocument();
    expect(screen.getByRole("switch", { name: "Model" })).toBeEnabled();
  });

  it("turns a role off", async () => {
    get.mockResolvedValue({ roles: ["organiser"], age_band: "18_plus" });
    disable.mockResolvedValue({ roles: [] });
    render(<RolesPane />);
    const organiser = await screen.findByRole("switch", { name: "Organiser" });
    await userEvent.click(organiser);
    expect(disable).toHaveBeenCalledWith("organiser");
    await waitFor(() =>
      expect(organiser).toHaveAttribute("aria-checked", "false"),
    );
  });

  it("lists the Press and Buyer rows only where the server runs them", async () => {
    get.mockResolvedValue({ roles: [], age_band: "18_plus" });
    const { unmount } = render(<RolesPane />);
    expect(await screen.findByTestId("role-row-press")).toBeInTheDocument();
    expect(screen.getByTestId("role-row-buyer")).toBeInTheDocument();
    unmount();
    render(
      <CapabilitiesProvider
        initial={{ ...ALL_CAPABILITIES, press_buyers: false }}
      >
        <RolesPane />
      </CapabilitiesProvider>,
    );
    await screen.findByRole("switch", { name: "Model" });
    expect(screen.queryByTestId("role-row-press")).toBeNull();
    expect(screen.queryByTestId("role-row-buyer")).toBeNull();
  });
});
