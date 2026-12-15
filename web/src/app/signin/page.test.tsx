import { beforeEach, describe, expect, it, vi } from "vitest";
import { act } from "react";
import { render, screen } from "@testing-library/react";
import type { SignInProviders } from "@/lib/sign-in-providers";
import { OPEN_DELETE_HREF } from "@/components/landing/public-pages-content";
import { DELETE_ACCOUNT_SCREEN } from "@/lib/support";
import SignInPage from "./page";

const request = vi.hoisted(() => ({ host: "apparule.test" }));
vi.mock("next/headers", () => ({
  headers: async () => new Headers({ host: request.host }),
}));
vi.mock("next/navigation", () => ({
  redirect: (url: string) => {
    throw new Error(`REDIRECT ${url}`);
  },
}));
const providers = vi.fn<() => Promise<SignInProviders>>();
vi.mock("@/lib/sign-in-providers", () => ({
  signInProviders: () => providers(),
}));
vi.mock("@/auth/SignInGate", () => ({
  SignInGate: ({
    children,
    redirectTo,
  }: {
    children: React.ReactNode;
    redirectTo?: string;
  }) => (
    <div data-part="gate" data-redirect-to={redirectTo}>
      {children}
    </div>
  ),
}));
vi.mock("@/auth/SignInFailureNotice", () => ({
  SignInFailureNotice: () => null,
}));
vi.mock("@/components/ui/GoogleAuthButton", () => ({
  GoogleAuthButton: ({ redirectTo }: { redirectTo?: string }) => (
    <button type="button" data-redirect-to={redirectTo}>
      Continue with Google
    </button>
  ),
}));
vi.mock("@/components/ui/AppleAuthButton", () => ({
  AppleAuthButton: ({ redirectTo }: { redirectTo?: string }) => (
    <button type="button" data-redirect-to={redirectTo}>
      Continue with Apple
    </button>
  ),
}));
vi.mock("@/components/ui/IdentifierCodeForm", () => ({
  IdentifierCodeForm: ({
    redirectTo,
    phoneEnabled,
  }: {
    redirectTo?: string;
    phoneEnabled?: boolean;
  }) => (
    <button
      type="button"
      data-redirect-to={redirectTo}
      data-phone-enabled={String(phoneEnabled)}
    >
      Continue
    </button>
  ),
}));

const renderPage = async (
  query: Record<string, string | string[] | undefined> = {},
) => {
  const page = await SignInPage({ searchParams: Promise.resolve(query) });
  let view!: ReturnType<typeof render>;
  // eslint-disable-next-line testing-library/no-unnecessary-act -- the page suspends on its providers promise until the act settles
  await act(async () => {
    view = render(page);
  });
  return view;
};

// Where the gate and each sign-in part send a person once signed in.
const landings = (container: HTMLElement) =>
  [...container.querySelectorAll("[data-redirect-to]")].map(
    (part) =>
      `${part.getAttribute("data-part") ?? part.textContent?.trim()}: ${part.getAttribute("data-redirect-to")}`,
  );

beforeEach(() => {
  providers.mockReset();
});

describe("sign-in page providers", () => {
  it("shows Apple's button when the API reports Apple configured", async () => {
    providers.mockResolvedValue({
      google: true,
      apple: true,
      email: true,
      phone: false,
    });
    await renderPage();
    expect(
      screen.getByRole("button", { name: /continue with apple/i }),
    ).toBeInTheDocument();
  });

  it("leaves Google and email, and no Apple button, when Apple is off", async () => {
    providers.mockResolvedValue({
      google: true,
      apple: false,
      email: true,
      phone: false,
    });
    await renderPage();
    expect(
      screen.queryByRole("button", { name: /continue with apple/i }),
    ).not.toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /continue with google/i }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: "Continue" }),
    ).toBeInTheDocument();
  });

  it.each([true, false])(
    "shows one sign-in form, and it texts codes only when the API says phone is %s",
    async (phone) => {
      providers.mockResolvedValue({
        google: true,
        apple: true,
        email: true,
        phone,
      });
      const { container } = await renderPage();
      const forms = container.querySelectorAll("[data-phone-enabled]");
      expect(forms).toHaveLength(1);
      expect(forms[0]).toHaveAttribute("data-phone-enabled", String(phone));
    },
  );
});

describe("sign-in page return path", () => {
  const all = (path: string) => [
    `gate: ${path}`,
    `Continue with Apple: ${path}`,
    `Continue with Google: ${path}`,
    `Continue: ${path}`,
  ];

  beforeEach(() =>
    providers.mockResolvedValue({
      google: true,
      apple: true,
      email: true,
      phone: false,
    }),
  );

  it("sends every sign-in from Open Delete Account to the Delete Account pane", async () => {
    const asked = new URL(OPEN_DELETE_HREF, "https://apparule.test");
    expect(asked.pathname).toBe("/signin");
    const redirectTo = asked.searchParams.get("redirectTo") ?? undefined;
    expect(redirectTo).toBe(DELETE_ACCOUNT_SCREEN);
    const { container } = await renderPage({ redirectTo });
    expect(landings(container)).toEqual(all(DELETE_ACCOUNT_SCREEN));
  });

  it("returns to the page an ended session was on, given as next", async () => {
    const { container } = await renderPage({
      next: "/dashboard/orders/o1?tab=thread",
    });
    expect(landings(container)).toEqual(all("/dashboard/orders/o1?tab=thread"));
  });

  it("takes redirectTo over next", async () => {
    const { container } = await renderPage({
      redirectTo: "/dashboard/settings",
      next: "/dashboard/orders",
    });
    expect(landings(container)).toEqual(all("/dashboard/settings"));
  });

  it("refuses another site given as next", async () => {
    const { container } = await renderPage({ next: "https://evil.example/x" });
    expect(landings(container)).toEqual(all("/dashboard"));
  });

  it.each([
    ["another site", "https://evil.example/phish"],
    ["a protocol-relative host", "//evil.example"],
    ["a backslash host", "/\\evil.example"],
    ["the sign-in page itself", "/signin?redirectTo=/dashboard"],
    ["a repeated parameter", ["/dashboard/settings", "/x"]],
    ["nothing", undefined],
  ])("refuses %s and lands on the dashboard", async (_name, redirectTo) => {
    const { container } = await renderPage({ redirectTo });
    expect(landings(container)).toEqual(all("/dashboard"));
  });
});

// Sign-in finishes on the host that owns the provider callback: started on any
// other host of the app, the state it saved would not be there when it returns.
describe("sign-in starts on the callback host", () => {
  const withCallback = (callbackOrigin: string) =>
    providers.mockResolvedValue({
      google: true,
      apple: true,
      email: true,
      phone: false,
      callbackOrigin,
    });

  it("moves /signin from another host to the callback host, keeping the return path", async () => {
    withCallback("https://apparule.cuesoft.io");
    request.host = "staging.apparule.com";
    await expect(
      renderPage({ redirectTo: "/dashboard/orders" }),
    ).rejects.toThrow(
      "REDIRECT https://apparule.cuesoft.io/signin?redirectTo=%2Fdashboard%2Forders&sso_host=1",
    );
  });

  it("starts there on the callback host itself", async () => {
    withCallback("https://apparule.cuesoft.io");
    request.host = "apparule.cuesoft.io";
    await renderPage();
    expect(
      screen.getByRole("button", { name: /continue with google/i }),
    ).toBeInTheDocument();
  });

  it("does not move twice", async () => {
    withCallback("https://apparule.cuesoft.io");
    request.host = "staging.apparule.com";
    await renderPage({ sso_host: "1" });
    expect(
      screen.getByRole("button", { name: /continue with google/i }),
    ).toBeInTheDocument();
  });
});
