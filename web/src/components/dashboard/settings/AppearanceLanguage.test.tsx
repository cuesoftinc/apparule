// The language rows of Appearance keep the pick in the browser and save it on the account, so the server's own text
// (notifications, push, email) is written in the same language.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const setLanguage = vi.fn();
vi.mock("@/models/repositories/account-repo", () => ({
  accountRepo: { setLanguage: (...a: unknown[]) => setLanguage(...a) },
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push: vi.fn(), replace: vi.fn(), back: vi.fn() }),
}));
vi.mock("@/design/ThemeProvider", () => ({
  useTheme: () => ({ preference: "system", setPreference: vi.fn() }),
}));

import { I18nProvider } from "@/i18n/I18nProvider";
import { AppearancePane } from "./AppearancePane";

beforeEach(() => {
  setLanguage.mockReset().mockResolvedValue({});
  window.localStorage.clear();
});

const pane = () =>
  render(
    <I18nProvider>
      <AppearancePane />
    </I18nProvider>,
  );

describe("the language rows of Appearance", () => {
  it("save each pick on the account", async () => {
    pane();
    await userEvent.click(screen.getByRole("radio", { name: "Français" }));
    expect(setLanguage).toHaveBeenLastCalledWith("fr");
    await userEvent.click(screen.getByRole("radio", { name: "العربية" }));
    expect(setLanguage).toHaveBeenLastCalledWith("ar");
    expect(setLanguage).toHaveBeenCalledTimes(2);
  });

  it("save the browser's language when the pick goes back to the device", async () => {
    pane();
    await userEvent.click(screen.getByRole("radio", { name: "Kiswahili" }));
    expect(setLanguage).toHaveBeenLastCalledWith("sw");
    await userEvent.click(
      screen.getByRole("radio", { name: /Device|Appareil|Dispositivo|Kifaa/ }),
    );
    // jsdom's browser speaks English.
    await waitFor(() => expect(setLanguage).toHaveBeenLastCalledWith("en"));
  });

  it("do not fail the pick when the save is refused", async () => {
    setLanguage.mockRejectedValue(new Error("signed out"));
    pane();
    await userEvent.click(screen.getByRole("radio", { name: "Português" }));
    expect(screen.getByRole("radio", { name: "Português" })).toBeChecked();
  });
});
