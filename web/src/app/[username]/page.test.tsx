// /{username}: the profile address forwards to the profile, and a reserved or
// impossible name is a 404 instead of a forward.
import { beforeEach, describe, expect, it, vi } from "vitest";

const redirect = vi.fn((to: string) => {
  throw new Error(`redirect ${to}`);
});
const notFound = vi.fn(() => {
  throw new Error("not found");
});
vi.mock("next/navigation", () => ({
  redirect: (to: string) => redirect(to),
  notFound: () => notFound(),
}));

import ProfileAddressPage from "./page";

const params = (username: string) => ({
  params: Promise.resolve({ username }),
});

beforeEach(() => vi.clearAllMocks());

describe("/{username}", () => {
  it("forwards to the profile", async () => {
    await expect(ProfileAddressPage(params("ibukun"))).rejects.toThrow(
      "redirect /dashboard/ibukun",
    );
    await expect(ProfileAddressPage(params("Kiki.Studio"))).rejects.toThrow(
      "redirect /dashboard/kiki.studio",
    );
  });

  it("is a 404 for an app page's name, never that page", async () => {
    await expect(ProfileAddressPage(params("settings"))).rejects.toThrow(
      "not found",
    );
    expect(redirect).not.toHaveBeenCalled();
  });

  it("is a 404 for a name no account can hold", async () => {
    await expect(ProfileAddressPage(params("no"))).rejects.toThrow("not found");
    expect(redirect).not.toHaveBeenCalled();
  });
});
