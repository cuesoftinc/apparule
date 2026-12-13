// Settings panes: states and actions for Account and Data, Notifications,
// Privacy and Consent, Appearance, Profile Location and Edit Profile.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { ApiError } from "@/lib/api";
import {
  baseAccount,
  push,
  replace,
  settingsData,
  showToast,
} from "./settings-test-utils";

let data = settingsData();
vi.mock("./settings-context", () => ({ useSettingsData: () => data }));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push, replace, back: vi.fn() }),
}));
vi.mock("../toast-context", () => ({ useToasts: () => ({ showToast }) }));
const countries = vi.fn();
vi.mock("@/models/repositories/reference-repo", () => ({
  referenceRepo: { countries: () => countries() },
}));
const COUNTRY_LIST = [
  { code: "GH", name: "Ghana", currency: "GHS" },
  { code: "JP", name: "Japan", currency: "JPY" },
  { code: "NG", name: "Nigeria", currency: "NGN" },
];
const setPreference = vi.fn();
let preference = "system";
vi.mock("@/design/ThemeProvider", () => ({
  useTheme: () => ({ preference, setPreference }),
}));

import { AccountDataPane } from "./AccountDataPane";
import { AppearancePane } from "./AppearancePane";
import { EditProfilePane } from "./EditProfilePane";
import { LocationPane } from "./LocationPane";
import { NotificationsPane } from "./NotificationsPane";
import { historyRows, PrivacyPane } from "./PrivacyPane";
import { resetCountriesForTest } from "@/controllers/use-countries";

beforeEach(() => {
  data = settingsData();
  resetCountriesForTest();
  countries.mockReset().mockResolvedValue(COUNTRY_LIST);
  preference = "system";
  push.mockReset();
  replace.mockReset();
  showToast.mockReset();
  setPreference.mockReset();
});

describe("AccountDataPane", () => {
  it("lists the data rows and the Delete Account link", () => {
    render(<AccountDataPane />);
    expect(screen.getByText("Your Data")).toBeInTheDocument();
    expect(
      screen.getByRole("link", { name: /Measurement Vault/ }),
    ).toHaveAttribute("href", "/dashboard/vault");
    expect(
      screen.getByRole("link", { name: /Delete Account/ }),
    ).toHaveAttribute("href", "/dashboard/settings/account/delete");
    expect(screen.getByText("Google")).toBeInTheDocument();
  });

  it("downloads the export", async () => {
    URL.revokeObjectURL = vi.fn();
    HTMLAnchorElement.prototype.click = vi.fn();
    render(<AccountDataPane />);
    await userEvent.click(
      screen.getByRole("button", { name: /Download My Data/ }),
    );
    expect(data.exportData).toHaveBeenCalled();
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "success",
        message: "Export downloaded",
      }),
    );
  });

  it("reports an export that failed", async () => {
    data = settingsData({ exportData: vi.fn().mockRejectedValue(new Error()) });
    render(<AccountDataPane />);
    await userEvent.click(
      screen.getByRole("button", { name: /Download My Data/ }),
    );
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith(
        expect.objectContaining({ kind: "error" }),
      ),
    );
  });

  it("explains a pending deletion and locks the delete row", () => {
    data = settingsData({
      account: baseAccount({ deletion_state: "deletion_pending" }),
    });
    render(<AccountDataPane />);
    expect(screen.getByText(/deletion requested/i)).toBeInTheDocument();
    expect(
      screen.queryByRole("link", { name: /Delete Account/ }),
    ).not.toBeInTheDocument();
  });
});

describe("NotificationsPane", () => {
  it("shows the seven switches in their groups", () => {
    render(<NotificationsPane />);
    for (const name of [
      "Likes",
      "Comments",
      "New Followers",
      "Messages",
      "Live Started",
      "Event Reminders",
      "Ads and Offers",
    ]) {
      expect(screen.getByRole("switch", { name })).toBeInTheDocument();
    }
    expect(screen.getByRole("switch", { name: "Likes" })).toBeChecked();
    expect(
      screen.getByRole("switch", { name: "New Followers" }),
    ).not.toBeChecked();
    expect(screen.getByRole("group", { name: "Offers" })).toBeInTheDocument();
  });

  it("saves a toggle", async () => {
    render(<NotificationsPane />);
    await userEvent.click(
      screen.getByRole("switch", { name: "New Followers" }),
    );
    expect(data.setPref).toHaveBeenCalledWith("new_followers", true);
  });

  it("tells the user when a toggle did not save", async () => {
    data = settingsData({ setPref: vi.fn().mockRejectedValue(new Error()) });
    render(<NotificationsPane />);
    await userEvent.click(screen.getByRole("switch", { name: "Likes" }));
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "error",
        message: "Couldn't save the preference",
      }),
    );
  });
});

describe("PrivacyPane", () => {
  it("groups terms and privacy into one history line", () => {
    expect(
      historyRows([
        {
          document: "tos",
          version: "1.0",
          accepted_at: "2026-11-02T00:00:00Z",
        },
        {
          document: "privacy",
          version: "1.0",
          accepted_at: "2026-11-03T00:00:00Z",
        },
        {
          document: "capture",
          version: "1.0",
          accepted_at: "2026-11-22T00:00:00Z",
        },
      ]),
    ).toEqual([
      {
        title: "Terms and Privacy Policy",
        accepted_at: "2026-11-03T00:00:00Z",
      },
      { title: "Measurement Capture", accepted_at: "2026-11-22T00:00:00Z" },
    ]);
    expect(historyRows([])).toEqual([]);
  });

  it("the latest model-training record is the history line, a withdrawal included", () => {
    expect(
      historyRows([
        {
          document: "model_training",
          version: "1",
          granted: false,
          accepted_at: "2026-12-02T00:00:00Z",
        },
      ]),
    ).toEqual([
      {
        title: "Help Improve Measurements",
        accepted_at: "2026-12-02T00:00:00Z",
        withdrawn: true,
      },
    ]);
  });

  it("has nearby recommendations on and the model training switch off, and no photo processing switch", async () => {
    render(<PrivacyPane />);
    const nearby = screen.getByRole("switch", {
      name: "Use My City for Nearby Recommendations",
    });
    expect(nearby).toBeChecked();
    await userEvent.click(nearby);
    expect(data.setPrivacyPref).toHaveBeenCalledWith(
      "nearby_recommendations",
      false,
    );
    expect(
      screen.getByRole("switch", { name: "Help Improve Measurements" }),
    ).not.toBeChecked();
    expect(
      screen.queryByRole("switch", {
        name: "Process My Photos to Estimate Measurements",
      }),
    ).toBeNull();
    expect(screen.queryByText(/photo processing/i)).toBeNull();
  });

  it("model training is off until the person grants it", async () => {
    render(<PrivacyPane />);
    const training = screen.getByRole("switch", {
      name: "Help Improve Measurements",
    });
    expect(training).not.toBeChecked();
    expect(training).toBeEnabled();
    await userEvent.click(training);
    expect(data.setPrivacyPref).toHaveBeenCalledWith("model_training", true);
  });

  it("withdraws model training that was granted", async () => {
    data = settingsData({
      account: baseAccount({
        privacy_prefs: {
          nearby_recommendations: true,
          model_training: true,
          share_links: false,
          appear_on_guest_lists: true,
        },
      }),
    });
    render(<PrivacyPane />);
    const training = screen.getByRole("switch", {
      name: "Help Improve Measurements",
    });
    expect(training).toBeChecked();
    await userEvent.click(training);
    expect(data.setPrivacyPref).toHaveBeenCalledWith("model_training", false);
  });

  it("Appear on Guest Lists is on until the person turns it off", async () => {
    data = settingsData();
    render(<PrivacyPane />);
    const appear = screen.getByRole("switch", {
      name: "Appear on Guest Lists",
    });
    expect(appear).toBeChecked();
    await userEvent.click(appear);
    expect(data.setPrivacyPref).toHaveBeenCalledWith(
      "appear_on_guest_lists",
      false,
    );
  });

  it("a 13 to 17 account cannot switch model training on", async () => {
    data = settingsData({ account: baseAccount({ age_band: "13_17" }) });
    render(<PrivacyPane />);
    const training = screen.getByRole("switch", {
      name: "Help Improve Measurements",
    });
    expect(training).toBeDisabled();
    expect(training).not.toBeChecked();
    await userEvent.click(training);
    expect(data.setPrivacyPref).not.toHaveBeenCalled();
    expect(
      screen.getByText("Only accounts aged 18 and over can switch this on."),
    ).toBeInTheDocument();
  });

  it("shows a withdrawn training consent in the history", () => {
    data = settingsData({
      consent: [
        {
          document: "model_training",
          version: "1",
          granted: false,
          accepted_at: "2026-11-02T00:00:00Z",
        },
      ],
    });
    render(<PrivacyPane />);
    expect(screen.getByTestId("consent-history")).toHaveTextContent(
      "Help Improve MeasurementsWithdrawn 2 Nov 2026",
    );
  });

  it("starts both consents off and saves a switch", async () => {
    render(<PrivacyPane />);
    const training = screen.getByRole("switch", {
      name: "Help Improve Measurements",
    });
    expect(training).not.toBeChecked();
    expect(
      screen.getByRole("switch", { name: "Share Links" }),
    ).not.toBeChecked();
    await userEvent.click(training);
    expect(data.setPrivacyPref).toHaveBeenCalledWith("model_training", true);
  });

  it("lists the consent history with dates", () => {
    data = settingsData({
      consent: [
        {
          document: "tos",
          version: "1.0",
          accepted_at: "2026-11-02T00:00:00Z",
        },
      ],
    });
    render(<PrivacyPane />);
    expect(screen.getByTestId("consent-history")).toHaveTextContent(
      "Terms and Privacy PolicyAccepted 2 Nov 2026",
    );
  });

  it("says when there are no records and shows the retention note", () => {
    render(<PrivacyPane />);
    expect(screen.getByText("No consent records yet.")).toBeInTheDocument();
    expect(
      screen.getByText(
        /Capture photos are deleted automatically 30 days after a session is saved\. Measurements stay in your vault/,
      ),
    ).toBeInTheDocument();
  });
});

describe("AppearancePane", () => {
  it("marks the stored preference and changes it on click", async () => {
    preference = "light";
    render(<AppearancePane />);
    expect(screen.getByRole("radio", { name: "Light" })).toBeChecked();
    await userEvent.click(screen.getByRole("radio", { name: /Dark/ }));
    expect(setPreference).toHaveBeenCalledWith("dark");
  });

  it("moves with the arrow keys", async () => {
    render(<AppearancePane />);
    screen.getByRole("radio", { name: /System/ }).focus();
    await userEvent.keyboard("{ArrowDown}");
    expect(setPreference).toHaveBeenLastCalledWith("light");
    await userEvent.keyboard("{ArrowUp}");
    expect(setPreference).toHaveBeenLastCalledWith("system");
    await userEvent.keyboard("{ArrowUp}");
    expect(setPreference).toHaveBeenLastCalledWith("dark");
  });
});

describe("LocationPane", () => {
  it("fills the stored location and keeps Save Location off until it changes", async () => {
    render(<LocationPane />);
    expect(screen.getByLabelText("City")).toHaveValue("Lagos");
    const save = screen.getByRole("button", { name: "Save Location" });
    expect(save).toBeDisabled();
    await userEvent.clear(screen.getByLabelText("City"));
    await userEvent.type(screen.getByLabelText("City"), "Abuja");
    expect(save).toBeEnabled();
  });

  it("saves the location and confirms", async () => {
    render(<LocationPane />);
    await userEvent.clear(screen.getByLabelText("City"));
    await userEvent.type(screen.getByLabelText("City"), "Abuja");
    await userEvent.click(
      screen.getByRole("button", { name: "Save Location" }),
    );
    expect(data.updateAccount).toHaveBeenCalledWith({
      profile_location: { city: "Abuja", state: "Lagos", country: "NG" },
    });
    await waitFor(() =>
      expect(showToast).toHaveBeenCalledWith({
        kind: "success",
        message: "Location saved",
      }),
    );
  });

  it("goes back to where it was sent from once the location is saved", async () => {
    window.history.pushState(
      {},
      "",
      "/dashboard/settings/location?next=/dashboard/designer/onboarding",
    );
    render(<LocationPane />);
    await userEvent.clear(screen.getByLabelText("City"));
    await userEvent.type(screen.getByLabelText("City"), "Abuja");
    await userEvent.click(
      screen.getByRole("button", { name: "Save Location" }),
    );
    await waitFor(() =>
      expect(push).toHaveBeenCalledWith("/dashboard/designer/onboarding"),
    );
    window.history.pushState({}, "", "/");
  });

  it("assumes no country: a city waits for one, then saves the pick", async () => {
    data = settingsData({
      account: { ...data.account!, profile_location: null },
    });
    render(<LocationPane />);
    expect(screen.getByLabelText("Country")).toHaveTextContent(
      "Select your country",
    );
    await userEvent.type(screen.getByLabelText("City"), "Accra");
    const save = screen.getByRole("button", { name: "Save Location" });
    expect(save).toBeDisabled();
    await userEvent.click(screen.getByLabelText("Country"));
    await userEvent.click(await screen.findByRole("option", { name: "Ghana" }));
    expect(save).toBeEnabled();
    await userEvent.click(save);
    expect(data.updateAccount).toHaveBeenCalledWith({
      profile_location: { city: "Accra", state: "Accra", country: "GH" },
    });
  });

  it("saves a country alone, and Not Set with no city clears it", async () => {
    render(<LocationPane />);
    await userEvent.clear(screen.getByLabelText("City"));
    await userEvent.clear(screen.getByLabelText("State"));
    await userEvent.click(
      screen.getByRole("button", { name: "Save Location" }),
    );
    expect(data.updateAccount).toHaveBeenLastCalledWith({
      profile_location: { city: "", state: "", country: "NG" },
    });
    await userEvent.clear(screen.getByLabelText("City"));
    await userEvent.clear(screen.getByLabelText("State"));
    await userEvent.click(screen.getByLabelText("Country"));
    await userEvent.click(
      await screen.findByRole("option", { name: "Not set" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Save Location" }),
    );
    expect(data.updateAccount).toHaveBeenLastCalledWith({
      profile_location: null,
    });
  });

  it("offers every country the API lists, and names a saved one outside it", async () => {
    data = settingsData({
      account: {
        ...data.account!,
        profile_location: { city: "", state: "", country: "JP" },
      },
    });
    render(<LocationPane />);
    expect(screen.getByLabelText("Country")).toHaveTextContent("Japan");
    await userEvent.click(screen.getByLabelText("Country"));
    expect(
      await screen.findByRole("option", { name: "Ghana" }),
    ).toBeInTheDocument();
    expect(screen.queryByRole("option", { name: "Canada" })).toBeNull();
  });

  it("names a saved country while the list is still unread, then reads it again after a failure", async () => {
    vi.useFakeTimers({ shouldAdvanceTime: true });
    try {
      countries
        .mockReset()
        .mockRejectedValueOnce(new Error("offline"))
        .mockResolvedValue(COUNTRY_LIST);
      data = settingsData({
        account: {
          ...data.account!,
          profile_location: { city: "", state: "", country: "KR" },
        },
      });
      render(<LocationPane />);
      expect(screen.getByLabelText("Country")).toHaveTextContent("South Korea");
      await waitFor(() => expect(countries).toHaveBeenCalledTimes(1));
      await vi.advanceTimersByTimeAsync(1_500);
      await waitFor(() => expect(countries).toHaveBeenCalledTimes(2));
      await userEvent.click(screen.getByLabelText("Country"));
      expect(
        await screen.findByRole("option", { name: "Japan" }),
      ).toBeInTheDocument();
    } finally {
      vi.useRealTimers();
    }
  });

  it("shows a save failure in the pane", async () => {
    data = settingsData({
      updateAccount: vi.fn().mockRejectedValue(new Error()),
    });
    render(<LocationPane />);
    await userEvent.clear(screen.getByLabelText("City"));
    await userEvent.type(screen.getByLabelText("City"), "Abuja");
    await userEvent.click(
      screen.getByRole("button", { name: "Save Location" }),
    );
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn't save your location",
    );
  });
});

describe("EditProfilePane", () => {
  afterEach(() => vi.unstubAllEnvs());

  it("offers the bio to a customer too", () => {
    data = settingsData({ account: baseAccount({ bio: "Hello." }) });
    render(<EditProfilePane />);
    expect(screen.getByLabelText("Bio")).toHaveValue("Hello.");
    expect(screen.getByLabelText("Name")).toHaveValue("Kiki Adeyemi");
  });

  it("shows the bio and the profile address for a designer", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    data = settingsData({
      account: baseAccount({
        designer: { enabled: true, kyc_complete: true },
        bio: "Ankara looks.",
      }),
    });
    render(<EditProfilePane />);
    expect(screen.getByLabelText("Bio")).toHaveValue("Ankara looks.");
    expect(
      screen.getByText("apparule.cuesoft.io/kiki.adeyemi"),
    ).toBeInTheDocument();
  });

  it("shows the profile address on this deployment's own host", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    render(<EditProfilePane />);
    expect(screen.getByText("apparule.com/kiki.adeyemi")).toBeInTheDocument();
  });

  it("saves only what changed", async () => {
    render(<EditProfilePane />);
    const save = screen.getByRole("button", { name: "Save Changes" });
    expect(save).toBeDisabled();
    await userEvent.clear(screen.getByLabelText("Name"));
    await userEvent.type(screen.getByLabelText("Name"), "Kiki A");
    await userEvent.click(save);
    expect(data.updateAccount).toHaveBeenCalledWith({ display_name: "Kiki A" });
  });

  it("explains a taken username", async () => {
    data = settingsData({
      updateAccount: vi
        .fn()
        .mockRejectedValue(new ApiError("name_taken", "taken", 409)),
    });
    render(<EditProfilePane />);
    await userEvent.clear(screen.getByLabelText("Username"));
    await userEvent.type(screen.getByLabelText("Username"), "amara.designs");
    await userEvent.click(screen.getByRole("button", { name: "Save Changes" }));
    expect(
      await screen.findByText("That username is taken."),
    ).toBeInTheDocument();
  });
});
