// Shared fixtures for the Settings pane tests.
import { vi } from "vitest";
import type { Account } from "@/models";

export const push = vi.fn();
export const replace = vi.fn();
export const showToast = vi.fn();

export function baseAccount(overrides: Partial<Account> = {}): Account {
  return {
    id: "acc-kiki",
    google_sub: "sub",
    email: "kiki@example.com",
    username: "kiki.adeyemi",
    display_name: "Kiki Adeyemi",
    sign_in_method: "google",
    avatar_url: null,
    profile_location: { city: "Lagos", state: "Lagos", country: "NG" },
    deletion_state: "active",
    designer: { enabled: false, kyc_complete: false },
    is_staff: false,
    measurement_template: "women",
    notification_prefs: {
      quotes: true,
      order_status: true,
      payouts: true,
      likes: true,
      comments: true,
      new_followers: false,
      messages: true,
      live_started: true,
      event_reminders: true,
      ads_and_offers: false,
    },
    privacy_prefs: {
      nearby_recommendations: true,
      model_training: false,
      share_links: false,
      appear_on_guest_lists: true,
    },
    consent: [],
    created_at: "2026-01-01T00:00:00Z",
    ...overrides,
  };
}

export function settingsData(overrides: Record<string, unknown> = {}) {
  return {
    account: baseAccount(),
    consent: [],
    loading: false,
    error: null,
    reload: vi.fn(),
    setPref: vi.fn().mockResolvedValue(undefined),
    setPrivacyPref: vi.fn().mockResolvedValue(undefined),
    updateAccount: vi.fn().mockResolvedValue(baseAccount()),
    exportData: vi.fn().mockResolvedValue("blob:x"),
    exporting: false,
    requestDeletion: vi.fn().mockResolvedValue(baseAccount()),
    deleting: false,
    ...overrides,
  };
}
