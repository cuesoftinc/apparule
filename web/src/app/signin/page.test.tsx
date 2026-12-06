import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import type { SignInProviders } from "@/lib/sign-in-providers";
import SignInPage from "./page";

const providers = vi.fn<() => Promise<SignInProviders>>();
vi.mock("@/lib/sign-in-providers", () => ({
  signInProviders: () => providers(),
}));
vi.mock("@/auth/SignInGate", () => ({
  SignInGate: ({ children }: { children: React.ReactNode }) => <>{children}</>,
}));
vi.mock("@/auth/SignInFailureNotice", () => ({
  SignInFailureNotice: () => null,
}));
vi.mock("@/components/ui/GoogleAuthButton", () => ({
  GoogleAuthButton: () => <button type="button">Continue with Google</button>,
}));
vi.mock("@/components/ui/AppleAuthButton", () => ({
  AppleAuthButton: () => <button type="button">Continue with Apple</button>,
}));
vi.mock("@/components/ui/EmailCodeForm", () => ({
  EmailCodeForm: () => <button type="button">Continue with Email</button>,
}));

const renderPage = async () =>
  render(await SignInPage({ searchParams: Promise.resolve({}) }));

beforeEach(() => providers.mockReset());

describe("sign-in page providers", () => {
  it("shows Apple's button when the API reports Apple configured", async () => {
    providers.mockResolvedValue({ google: true, apple: true, email: true });
    await renderPage();
    expect(
      screen.getByRole("button", { name: /continue with apple/i }),
    ).toBeInTheDocument();
  });

  it("leaves Google and email, and no Apple button, when Apple is off", async () => {
    providers.mockResolvedValue({ google: true, apple: false, email: true });
    await renderPage();
    expect(
      screen.queryByRole("button", { name: /continue with apple/i }),
    ).not.toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /continue with google/i }),
    ).toBeInTheDocument();
    expect(
      screen.getByRole("button", { name: /continue with email/i }),
    ).toBeInTheDocument();
  });
});
