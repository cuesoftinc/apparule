// What the browser would send to monitoring from the pages a client or a parent opens by link: never the link's secret, and no
// names or values read off the page.
import { beforeEach, describe, expect, it, vi } from "vitest";

vi.mock("@/config/observability", () => ({
  datadogBrowserEnv: {
    applicationId: "app",
    clientToken: "pub",
    service: "apparule-web",
    site: "datadoghq.com",
    env: "production",
    version: "1",
    sessionReplaySampleRate: 0,
  },
}));

type Options = {
  defaultPrivacyLevel?: string;
  enablePrivacyForActionName?: boolean;
  beforeSend: (event: object, context: object) => boolean | void;
};

const SECRET = "eyJhbGciOi.made-up_secret.Zm9v";

async function started(path: string) {
  vi.resetModules();
  window.history.replaceState(null, "", path);
  // The library puts the two started SDKs on the window; the test reads what it starts them with.
  await import("@cuesoftinc/observability-react/nextjs");
  const sdk = window as unknown as Record<
    "DD_RUM" | "DD_LOGS",
    { init: (o: object) => void }
  >;
  const rum = vi.spyOn(sdk.DD_RUM, "init").mockImplementation(() => {});
  const logs = vi.spyOn(sdk.DD_LOGS, "init").mockImplementation(() => {});
  await import("./instrumentation-client");
  return {
    rum: rum.mock.lastCall![0] as unknown as Options,
    logs: logs.mock.lastCall![0] as unknown as Options,
  };
}

describe("monitoring on the pages opened by link", () => {
  beforeEach(() => vi.restoreAllMocks());

  it.each(["/client-copy", "/client-consent", "/parent-consent"])(
    "%s sends its path without the secret",
    async (path) => {
      const { rum, logs } = await started(`${path}#${SECRET}`);
      expect(rum.defaultPrivacyLevel).toBe("mask");
      expect(rum.enablePrivacyForActionName).toBe(true);

      const url = `https://apparule.com${path}#${SECRET}`;
      const view = { url, referrer: url };
      const events = [
        { type: "view", view: { ...view } },
        { type: "action", view: { ...view }, action: { type: "click" } },
        {
          type: "resource",
          view: { ...view },
          resource: { type: "fetch", url },
        },
        {
          type: "error",
          view: { ...view },
          error: {
            source: "source",
            message: `could not open ${url}`,
            stack: `Error: x\n  at open @ ${url}:1:1`,
          },
        },
      ];
      for (const event of events) {
        expect(rum.beforeSend(event, {})).not.toBe(false);
        expect(event.view.url).toContain(path);
        expect(JSON.stringify(event)).not.toContain(SECRET);
      }
      const line = {
        status: "error",
        message: `could not open ${url}`,
        view: { ...view },
      };
      logs.beforeSend(line, {});
      expect(line.view.url).toContain(path);
      expect(JSON.stringify(line)).not.toContain(SECRET);
    },
  );
});
