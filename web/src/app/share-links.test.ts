import { afterEach, describe, expect, it, vi } from "vitest";
import { GET as aasa } from "./.well-known/apple-app-site-association/route";
import { GET as assetlinks } from "./.well-known/assetlinks.json/route";

describe("universal links", () => {
  it("lists every shared path", async () => {
    const body = await aasa().json();
    const paths = body.applinks.details[0].components.map(
      (c: { "/": string }) => c["/"],
    );
    expect(paths).toEqual(["/p/*", "/reels/*", "/u/*", "/stories/*", "/e/*"]);
  });

  it("names the app by its team and bundle id", async () => {
    const body = await aasa().json();
    expect(body.applinks.details[0].appIDs).toEqual([
      "NRV8VYHXC8.io.cuesoft.apparule",
    ]);
  });
});

describe("android app links", () => {
  afterEach(() => {
    vi.unstubAllEnvs();
  });

  it("is an empty list until the signing fingerprints are set", async () => {
    vi.stubEnv("ANDROID_CERT_SHA256", "");
    expect(await assetlinks().json()).toEqual([]);
  });

  it("delegates all urls to the app for each signing fingerprint", async () => {
    vi.stubEnv("ANDROID_CERT_SHA256", " AA:BB:CC , DD:EE:FF ,, ");
    const body = await assetlinks().json();
    expect(body).toEqual([
      {
        relation: ["delegate_permission/common.handle_all_urls"],
        target: {
          namespace: "android_app",
          package_name: "io.cuesoft.apparule",
          sha256_cert_fingerprints: ["AA:BB:CC", "DD:EE:FF"],
        },
      },
    ]);
  });
});
