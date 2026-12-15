import { describe, expect, it } from "vitest";
import { signInHostRedirect } from "./sign-in-host";

const CALLBACK = "https://apparule.cuesoft.io";

describe("signInHostRedirect", () => {
  it("moves every other host of the app to the callback host", () => {
    for (const host of [
      "staging.apparule.com",
      "www.apparule.com",
      "apparule-sandbox--x.us-central1.hosted.app",
    ])
      expect(
        signInHostRedirect({
          callbackOrigin: CALLBACK,
          requestHost: host,
          query: {},
        }),
        host,
      ).toBe(`${CALLBACK}/signin?sso_host=1`);
  });

  it("keeps the return path and the message", () => {
    expect(
      signInHostRedirect({
        callbackOrigin: CALLBACK,
        requestHost: "staging.apparule.com",
        query: { redirectTo: "/dashboard/settings", error: "x" },
      }),
    ).toBe(
      `${CALLBACK}/signin?redirectTo=%2Fdashboard%2Fsettings&error=x&sso_host=1`,
    );
  });

  it("stays on the callback host, whatever its port or case", () => {
    for (const host of ["apparule.cuesoft.io", "Apparule.Cuesoft.io:443"])
      expect(
        signInHostRedirect({
          callbackOrigin: CALLBACK,
          requestHost: host,
          query: {},
        }),
      ).toBeNull();
    expect(
      signInHostRedirect({
        callbackOrigin: "http://localhost:8080",
        requestHost: "localhost:3000",
        query: {},
      }),
    ).toBeNull();
    expect(
      signInHostRedirect({
        callbackOrigin: "http://localhost:3000",
        requestHost: "127.0.0.1:3000",
        query: {},
      }),
    ).toBeNull();
  });

  it("does not move without a callback origin or a host, or twice", () => {
    expect(
      signInHostRedirect({
        callbackOrigin: undefined,
        requestHost: "a.test",
        query: {},
      }),
    ).toBeNull();
    expect(
      signInHostRedirect({
        callbackOrigin: CALLBACK,
        requestHost: null,
        query: {},
      }),
    ).toBeNull();
    expect(
      signInHostRedirect({
        callbackOrigin: CALLBACK,
        requestHost: "a.test",
        query: { sso_host: "1" },
      }),
    ).toBeNull();
  });
});
