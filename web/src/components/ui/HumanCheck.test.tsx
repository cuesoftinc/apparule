import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import { HumanCheck } from "./HumanCheck";
import type { TurnstileApi, TurnstileOptions } from "@/auth/turnstile";

const loadTurnstile = vi.fn<() => Promise<TurnstileApi>>();
vi.mock("@/auth/turnstile", async () => {
  const actual =
    await vi.importActual<typeof import("@/auth/turnstile")>(
      "@/auth/turnstile",
    );
  return { ...actual, loadTurnstile: () => loadTurnstile() };
});

const api = {
  render: vi.fn<(el: HTMLElement, o: TurnstileOptions) => string>(),
  reset: vi.fn<(id: string) => void>(),
  remove: vi.fn<(id: string) => void>(),
};

beforeEach(() => {
  api.render.mockReset().mockReturnValue("w1");
  api.reset.mockReset();
  api.remove.mockReset();
  loadTurnstile.mockReset().mockResolvedValue(api);
  delete document.documentElement.dataset.theme;
});

const options = () => api.render.mock.calls[0][1];

describe("HumanCheck", () => {
  it("renders the widget for the site key and the email-code action, quietly", async () => {
    render(
      <HumanCheck siteKey="key-1" onToken={vi.fn()} onUnavailable={vi.fn()} />,
    );
    await waitFor(() => expect(api.render).toHaveBeenCalledTimes(1));
    expect(api.render.mock.calls[0][0]).toBe(screen.getByTestId("human-check"));
    expect(options()).toMatchObject({
      sitekey: "key-1",
      action: "email-code",
      size: "flexible",
      appearance: "interaction-only",
      theme: "light",
    });
  });

  it("follows the page's dark theme", async () => {
    document.documentElement.dataset.theme = "dark";
    render(
      <HumanCheck siteKey="k" onToken={vi.fn()} onUnavailable={vi.fn()} />,
    );
    await waitFor(() => expect(api.render).toHaveBeenCalled());
    expect(options().theme).toBe("dark");
  });

  it("hands over a token, and null when it expires or times out", async () => {
    const onToken = vi.fn();
    render(
      <HumanCheck siteKey="k" onToken={onToken} onUnavailable={vi.fn()} />,
    );
    await waitFor(() => expect(api.render).toHaveBeenCalled());
    options().callback("tok");
    options()["expired-callback"]();
    options()["timeout-callback"]();
    expect(onToken.mock.calls).toEqual([["tok"], [null], [null]]);
  });

  it("reports a widget error as unavailable", async () => {
    const onToken = vi.fn();
    const onUnavailable = vi.fn();
    render(
      <HumanCheck
        siteKey="k"
        onToken={onToken}
        onUnavailable={onUnavailable}
      />,
    );
    await waitFor(() => expect(api.render).toHaveBeenCalled());
    options()["error-callback"]();
    expect(onToken).toHaveBeenCalledWith(null);
    expect(onUnavailable).toHaveBeenCalledTimes(1);
  });

  it("reports a script that cannot load as unavailable", async () => {
    loadTurnstile.mockRejectedValue(new Error("blocked"));
    const onUnavailable = vi.fn();
    render(
      <HumanCheck
        siteKey="k"
        onToken={vi.fn()}
        onUnavailable={onUnavailable}
      />,
    );
    await waitFor(() => expect(onUnavailable).toHaveBeenCalledTimes(1));
    expect(api.render).not.toHaveBeenCalled();
  });

  it("runs the check again only when the reset signal changes", async () => {
    const { rerender } = render(
      <HumanCheck
        siteKey="k"
        onToken={vi.fn()}
        onUnavailable={vi.fn()}
        resetSignal={0}
      />,
    );
    await waitFor(() => expect(api.render).toHaveBeenCalled());
    expect(api.reset).not.toHaveBeenCalled();
    rerender(
      <HumanCheck
        siteKey="k"
        onToken={vi.fn()}
        onUnavailable={vi.fn()}
        resetSignal={1}
      />,
    );
    expect(api.reset).toHaveBeenCalledWith("w1");
    rerender(
      <HumanCheck
        siteKey="k"
        onToken={vi.fn()}
        onUnavailable={vi.fn()}
        resetSignal={1}
      />,
    );
    expect(api.reset).toHaveBeenCalledTimes(1);
  });

  it("removes the widget when it unmounts", async () => {
    const { unmount } = render(
      <HumanCheck siteKey="k" onToken={vi.fn()} onUnavailable={vi.fn()} />,
    );
    await waitFor(() => expect(api.render).toHaveBeenCalled());
    unmount();
    expect(api.remove).toHaveBeenCalledWith("w1");
  });

  it("never renders into a component that unmounted while the script loaded", async () => {
    let release: (a: TurnstileApi) => void = () => {};
    loadTurnstile.mockReturnValue(new Promise((r) => (release = r)));
    const { unmount } = render(
      <HumanCheck siteKey="k" onToken={vi.fn()} onUnavailable={vi.fn()} />,
    );
    unmount();
    release(api);
    await Promise.resolve();
    expect(api.render).not.toHaveBeenCalled();
  });
});
