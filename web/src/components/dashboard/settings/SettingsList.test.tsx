// The Settings list (Figma Web 09): rows, the selected pane, Height Unit and
// Log Out.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import {
  baseAccount,
  push,
  replace,
  settingsData,
} from "./settings-test-utils";

let data = settingsData();
let account = baseAccount();
const signOut = vi.fn();
vi.mock("./settings-context", () => ({
  useSettingsData: () => data,
  SettingsProvider: ({ children }: { children: React.ReactNode }) => children,
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({ account, signOut }),
}));
vi.mock("@/design/ThemeProvider", () => ({
  useTheme: () => ({ preference: "dark", setPreference: vi.fn() }),
}));
import { CapabilitiesProvider } from "@/controllers/use-capabilities";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";
import { SettingsList } from "./SettingsList";
import { SettingsFrame } from "./SettingsFrame";
import { isSettingsIndex, paneForPath } from "./settings-nav";

let pathname = "/dashboard/settings";
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace, back: vi.fn() }),
  usePathname: () => pathname,
}));

beforeEach(() => {
  data = settingsData();
  account = baseAccount();
  push.mockReset();
  replace.mockReset();
  signOut.mockReset();
  signOut.mockResolvedValue(undefined);
  window.localStorage.clear();
  pathname = "/dashboard/settings";
});

describe("paneForPath", () => {
  it("maps every route to its pane", () => {
    expect(paneForPath("/dashboard/settings")).toBe("account");
    expect(paneForPath("/dashboard/settings/profile")).toBe("profile");
    expect(paneForPath("/dashboard/settings/account/delete")).toBe("account");
    expect(paneForPath("/dashboard/settings/notifications")).toBe(
      "notifications",
    );
    expect(paneForPath("/dashboard/settings/privacy")).toBe("privacy");
    expect(paneForPath("/dashboard/settings/location")).toBe("location");
    expect(paneForPath("/dashboard/settings/appearance")).toBe("appearance");
    expect(paneForPath("/dashboard/settings/body")).toBe("body");
    expect(paneForPath("/dashboard/settings/designer")).toBe("designer");
    expect(paneForPath("/dashboard/settings/payout")).toBe("payout");
    expect(paneForPath("/dashboard/earnings")).toBe("earnings");
    expect(paneForPath("/dashboard/designer/onboarding")).toBe("designer");
    expect(paneForPath("/dashboard/designer/onboarding", true)).toBe("payout");
  });

  it("knows the index", () => {
    expect(isSettingsIndex("/dashboard/settings")).toBe(true);
    expect(isSettingsIndex("/dashboard/settings/")).toBe(true);
    expect(isSettingsIndex("/dashboard/settings/privacy")).toBe(false);
  });
});

describe("SettingsList", () => {
  it("has the three sections and every Figma row", () => {
    render(<SettingsList active="account" />);
    for (const section of ["Account", "App", "Designers"]) {
      expect(
        screen.getByRole("heading", { name: section }),
      ).toBeInTheDocument();
    }
    for (const title of [
      "Edit Profile",
      "Account and Data",
      "Notifications",
      "Privacy and Consent",
      "Profile Location",
      "Appearance",
      "Body",
      "Height Unit",
      "Help and Support",
      "Become a Designer",
      "Payout Account",
      "Earnings",
      "Log Out",
    ]) {
      expect(screen.getByText(title)).toBeInTheDocument();
    }
    expect(screen.getByText("Dark")).toBeInTheDocument();
  });

  it("lists Body with the body the account's models show, linked to its pane", () => {
    account = baseAccount({ body_choice: "men" });
    render(<SettingsList active="body" />);
    const row = screen.getByTestId("settings-row-body");
    expect(row).toHaveAttribute("href", "/dashboard/settings/body");
    expect(row).toHaveAttribute("aria-current", "page");
    expect(row).toHaveTextContent("Man");
  });

  it("marks the open pane as current and links each row", () => {
    render(<SettingsList active="payout" />);
    const row = screen.getByTestId("settings-row-payout");
    expect(row).toHaveAttribute("aria-current", "page");
    expect(row).toHaveAttribute("href", "/dashboard/settings/payout");
    expect(screen.getByTestId("settings-row-account")).not.toHaveAttribute(
      "aria-current",
    );
    expect(screen.getByTestId("settings-row-earnings")).toHaveAttribute(
      "href",
      "/dashboard/earnings",
    );
  });

  it("hides the Payout Account row from an account the API never pays", () => {
    account = baseAccount({
      designer: {
        enabled: true,
        kyc_complete: false,
        payouts_available: false,
      },
    });
    render(<SettingsList active={null} />);
    expect(screen.queryByTestId("settings-row-payout")).not.toBeInTheDocument();
    expect(screen.getByTestId("settings-row-earnings")).toBeInTheDocument();
    expect(screen.getByTestId("settings-row-designer")).toHaveTextContent(
      "Designer profile activePayouts aren't available on this account",
    );
    expect(screen.queryByText("Sell made to measure looks")).toBeNull();
  });

  it("shows the Press Account and Buyer Account rows only where the server runs them", () => {
    const { unmount } = render(<SettingsList active={null} />);
    expect(screen.getByTestId("settings-row-press")).toBeInTheDocument();
    expect(screen.getByTestId("settings-row-buyer")).toBeInTheDocument();
    unmount();
    render(
      <CapabilitiesProvider
        initial={{ ...ALL_CAPABILITIES, press_buyers: false }}
      >
        <SettingsList active={null} />
      </CapabilitiesProvider>,
    );
    expect(screen.queryByTestId("settings-row-press")).toBeNull();
    expect(screen.queryByTestId("settings-row-buyer")).toBeNull();
    expect(screen.getByTestId("settings-row-profile")).toBeInTheDocument();
  });

  it("opens Help and Support in a new tab", () => {
    render(<SettingsList active={null} />);
    const link = screen.getByRole("link", { name: /Help and Support/ });
    expect(link).toHaveAttribute("target", "_blank");
    expect(link).toHaveAttribute("rel", "noreferrer");
  });

  it("Height Unit starts from the region and remembers the pick", async () => {
    render(<SettingsList active={null} />);
    const group = screen.getByRole("radiogroup", { name: "Height Unit" });
    expect(group).toBeInTheDocument();
    await userEvent.click(screen.getByRole("radio", { name: "ft in" }));
    expect(screen.getByRole("radio", { name: "ft in" })).toBeChecked();
    expect(window.localStorage.getItem("apparule.unit_system")).toBe(
      "imperial",
    );
    await userEvent.click(screen.getByRole("radio", { name: "cm" }));
    expect(window.localStorage.getItem("apparule.unit_system")).toBe("metric");
  });

  it("Log Out signs out and returns to sign-in", async () => {
    render(<SettingsList active={null} />);
    await userEvent.click(screen.getByRole("button", { name: "Log Out" }));
    await waitFor(() => expect(replace).toHaveBeenCalledWith("/signin"));
    expect(signOut).toHaveBeenCalled();
  });

  it("the back arrow goes to the own profile", async () => {
    render(<SettingsList active={null} />);
    await userEvent.click(
      screen.getByRole("button", { name: "Back to profile" }),
    );
    expect(push).toHaveBeenCalledWith("/dashboard/kiki.adeyemi");
  });
});

describe("SettingsFrame", () => {
  it("shows the list at the index and the pane on a sub-route", () => {
    const { rerender } = render(
      <SettingsFrame>
        <p>pane body</p>
      </SettingsFrame>,
    );
    const frame = screen.getByTestId("settings-frame");
    expect(frame).toBeInTheDocument();
    expect(
      screen.getByRole("heading", { level: 1, name: "Settings" }),
    ).toBeInTheDocument();
    pathname = "/dashboard/settings/privacy";
    rerender(
      <SettingsFrame>
        <p>pane body</p>
      </SettingsFrame>,
    );
    // The page title stays for 880 and up (list beside the pane) and is
    // hidden under 880, where the pane is the page.
    const title = screen.getByRole("heading", { level: 1, name: "Settings" });
    expect(title.closest("header")?.parentElement).toHaveClass(
      "hidden",
      "min-[880px]:flex",
    );
    expect(screen.getByText("pane body")).toBeInTheDocument();
  });

  it("the page title has one h1 and the rail opens it with no back arrow from 744", () => {
    pathname = "/dashboard/settings";
    render(
      <SettingsFrame>
        <p>pane body</p>
      </SettingsFrame>,
    );
    expect(screen.getAllByRole("heading", { level: 1 })).toHaveLength(1);
    expect(screen.getByRole("button", { name: "Back to profile" })).toHaveClass(
      "md:hidden",
    );
  });

  it("loading at the index shows the Settings placeholder skeleton", () => {
    data = settingsData({ loading: true, account: null });
    render(
      <SettingsFrame>
        <p>pane body</p>
      </SettingsFrame>,
    );
    expect(
      screen.getAllByTestId("settings-placeholder").length,
    ).toBeGreaterThan(0);
    expect(
      screen.getAllByRole("status", { name: "Loading" }).length,
    ).toBeGreaterThan(0);
    expect(screen.queryByText("pane body")).not.toBeInTheDocument();
  });

  it("an error at the index shows one Try Again that reloads", async () => {
    data = settingsData({ error: "boom", account: null });
    render(
      <SettingsFrame>
        <p>pane body</p>
      </SettingsFrame>,
    );
    expect(
      screen.getAllByText("Couldn't load settings").length,
    ).toBeGreaterThan(0);
    await userEvent.click(
      screen.getAllByRole("button", { name: "Try Again" })[0],
    );
    expect(data.reload).toHaveBeenCalled();
  });

  it("a sub-route pane loads on its own with the list intact", () => {
    pathname = "/dashboard/settings/privacy";
    data = settingsData({ loading: true, account: null });
    render(
      <SettingsFrame>
        <p>pane body</p>
      </SettingsFrame>,
    );
    expect(
      screen.queryByTestId("settings-placeholder"),
    ).not.toBeInTheDocument();
    expect(screen.getByText("pane body")).toBeInTheDocument();
    expect(screen.getByText("Edit Profile")).toBeInTheDocument();
  });
});
