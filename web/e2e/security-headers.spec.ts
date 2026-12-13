// Every response carries the security headers, and the pages that load third-party code (the landing, sign-in,
// the Scalar reference, the dashboard) still run under the policy: no securitypolicyviolation fires on them.
import { expect, test, type Page } from "@playwright/test";

const directive = (csp: string, name: string): string[] => {
  const found = csp
    .split(";")
    .map((part) => part.trim().split(/\s+/))
    .find(([first]) => first === name);
  return found ? found.slice(1) : [];
};

test.describe("response headers", () => {
  for (const path of ["/", "/signin", "/docs/api", "/no-such-page"]) {
    test(`${path} sends the security headers`, async ({ request }) => {
      const response = await request.get(path);
      const headers = response.headers();

      expect(headers["strict-transport-security"]).toMatch(
        /^max-age=\d{8,}; includeSubDomains$/,
      );
      expect(headers["x-frame-options"]).toBe("DENY");
      expect(headers["x-content-type-options"]).toBe("nosniff");
      expect(headers["referrer-policy"]).toBe(
        "strict-origin-when-cross-origin",
      );

      const permissions = headers["permissions-policy"];
      for (const feature of [
        "camera=(self)",
        "microphone=(self)",
        "geolocation=()",
      ]) {
        expect(permissions).toContain(feature);
      }
      expect(permissions).toContain(
        'payment=(self "https://checkout.paystack.com")',
      );

      const csp = headers["content-security-policy"];
      expect(csp).toBeTruthy();
      expect(directive(csp, "default-src")).toEqual(["'self'"]);
      expect(directive(csp, "frame-ancestors")).toEqual(["'none'"]);
      expect(directive(csp, "object-src")).toEqual(["'none'"]);
      expect(directive(csp, "base-uri")).toEqual(["'self'"]);
      expect(directive(csp, "form-action")).toEqual(["'self'"]);
    });
  }

  test("the policy names only the hosts the app talks to", async ({
    request,
  }) => {
    const csp = (await request.get("/")).headers()["content-security-policy"];

    const script = directive(csp, "script-src");
    expect(script).toEqual(
      expect.arrayContaining([
        "'self'",
        "https://js.paystack.co",
        "https://challenges.cloudflare.com",
        "https://static.cloudflareinsights.com",
      ]),
    );
    expect(script).not.toContain("*");
    expect(script).not.toContain("https:");

    const connect = directive(csp, "connect-src");
    expect(connect).toEqual(
      expect.arrayContaining([
        "'self'",
        "https://*.run.app",
        "wss://*.run.app",
        "https://cloudflareinsights.com",
      ]),
    );
    expect(connect.some((source) => source.includes("browser-intake-"))).toBe(
      true,
    );
    expect(connect).not.toContain("*");
    expect(connect).not.toContain("https:");

    expect(directive(csp, "frame-src")).toContain(
      "https://checkout.paystack.com",
    );
  });

  test("the proxy and the mock API carry them too", async ({ request }) => {
    const response = await request.get("/api/mock/v1/feed");
    expect(response.headers()["x-content-type-options"]).toBe("nosniff");
    expect(response.headers()["x-frame-options"]).toBe("DENY");
  });
});

async function watchViolations(page: Page): Promise<string[]> {
  const violations: string[] = [];
  await page.exposeFunction("reportViolation", (text: string) =>
    violations.push(text),
  );
  await page.addInitScript(() => {
    document.addEventListener("securitypolicyviolation", (event) => {
      (
        window as unknown as { reportViolation: (text: string) => void }
      ).reportViolation(
        `${event.violatedDirective} blocked ${event.blockedURI || "inline"}`,
      );
    });
  });
  return violations;
}

test.describe("the pages still run under the policy", () => {
  for (const path of ["/", "/signin", "/docs/api"]) {
    test(`${path} loads without a policy violation`, async ({ page }) => {
      const violations = await watchViolations(page);
      await page.goto(path);
      await page.waitForLoadState("networkidle");
      expect(violations).toEqual([]);
    });
  }

  test("the dashboard loads without a policy violation", async ({ page }) => {
    const violations = await watchViolations(page);
    await page.goto("/signin");
    await page.getByRole("button", { name: /continue with google/i }).click();
    await page.waitForURL("**/dashboard");
    await page.waitForLoadState("networkidle");
    expect(violations).toEqual([]);
  });
});
