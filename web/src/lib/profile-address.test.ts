// The profile address: this deployment's host plus the username, and the page it opens.
import { afterEach, describe, expect, it, vi } from "vitest";
import {
  liveHost,
  profileAddress,
  profileName,
  profilePath,
} from "./profile-address";

afterEach(() => vi.unstubAllEnvs());

describe("profileAddress", () => {
  it("is apparule.cuesoft.io/{username} on the open-source edition", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(profileAddress("ibukun")).toBe("apparule.cuesoft.io/ibukun");
  });

  it("is apparule.com/{username} on the commercial edition", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    expect(profileAddress("ibukun")).toBe("apparule.com/ibukun");
  });

  it("follows a self-hosted origin", () => {
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    expect(profileAddress("kiki.studio")).toBe("atelier.example/kiki.studio");
  });
});

describe("the host in use", () => {
  it("is the live host, not the edition's, off a dev machine", () => {
    const staging = {
      host: "staging.apparule.com",
      hostname: "staging.apparule.com",
    };
    expect(profileAddress("ibukun", liveHost(staging) ?? undefined)).toBe(
      "staging.apparule.com/ibukun",
    );
    expect(
      liveHost({ host: "localhost:3000", hostname: "localhost" }),
    ).toBeNull();
  });
});

describe("profilePath", () => {
  it("opens the profile, in lower case", () => {
    expect(profilePath("ibukun")).toBe("/dashboard/ibukun");
    expect(profilePath("Kiki.Studio")).toBe("/dashboard/kiki.studio");
    expect(profilePath("kiki%5Fadeyemi")).toBe("/dashboard/kiki_adeyemi");
  });

  it("refuses a reserved name, so the address never opens an app page", () => {
    for (const name of [
      "settings",
      "Messages",
      "dashboard",
      "signin",
      "robots.txt",
    ]) {
      expect(profilePath(name)).toBeNull();
    }
  });

  it("refuses a name no account can hold", () => {
    for (const name of [
      "ab",
      "a".repeat(31),
      "kiki-adeyemi",
      "kiki adeyemi",
      "%E0%A4%A",
      "..%2Fsettings",
    ]) {
      expect(profilePath(name)).toBeNull();
    }
    expect(profileName("..%2Fsettings")).toBeNull();
  });
});
