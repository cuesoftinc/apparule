// A sponsored group in the story viewer: Sponsored chip, ad menu, impression
// after a second, click on the call to action, hide leaves, stepping by key.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { StoryStop } from "@/models";

const ads = vi.hoisted(() => ({
  event: vi.fn(() => Promise.resolve()),
  hide: vi.fn(() => Promise.resolve()),
  why: vi.fn(() =>
    Promise.resolve({ reasons: ["You follow Atelier Zainab."] }),
  ),
}));
vi.mock("@/models/repositories/ads-repo", () => ({ adsRepo: ads }));
vi.mock("@/models/repositories/stories-repo", () => ({
  storiesRepo: { forAccount: vi.fn(() => new Promise(() => undefined)) },
}));
vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: { fileReport: vi.fn(), block: vi.fn() },
}));

import { StoryViewerDialog } from "./StoryViewerDialog";
import { ToastProvider } from "../toast-context";

const ad = (n: number): StoryStop => ({
  username: `ad:serve-${n}`,
  display_name: "Atelier Zainab",
  avatar_url: null,
  ad: {
    serve_id: `serve-${n}`,
    label: "Sponsored",
    advertiser: {
      username: "atelier.zainab",
      display_name: "Atelier Zainab",
      avatar_url: null,
    },
    cta: "view_profile",
    expires_at: "2026-12-10T00:00:00Z",
    kind: "story_ad",
    media_url: "/demo/outfit-w01.jpg",
    headline: "Aso-oke, cut to your measure",
  },
});
const stops: StoryStop[] = [
  { username: "maisonbisi", display_name: "Maison Bisi", avatar_url: null },
  ad(1),
  { username: "amara.designs", display_name: "Amara", avatar_url: null },
];

function open(over: Record<string, unknown> = {}) {
  const h = {
    onNavigate: vi.fn(),
    onClose: vi.fn(),
    onOpenLook: vi.fn(),
    onAccountSeen: vi.fn(),
    onDeleted: vi.fn(),
    onAdHidden: vi.fn(),
  };
  render(
    <ToastProvider>
      <StoryViewerDialog
        username="ad:serve-1"
        accounts={stops}
        ownUsername={null}
        {...h}
        {...over}
      />
    </ToastProvider>,
  );
  return h;
}

beforeEach(() => {
  vi.clearAllMocks();
});
afterEach(() => vi.useRealTimers());

describe("the sponsored story group", () => {
  it("draws the ad with the Sponsored chip, the headline and the call to action", () => {
    open();
    expect(screen.getByTestId("story-ad-card")).toBeTruthy();
    expect(screen.getByRole("button", { name: "Sponsored" })).toBeTruthy();
    expect(screen.getByText("Aso-oke, cut to your measure")).toBeTruthy();
    expect(screen.getByRole("link", { name: "View Profile" })).toBeTruthy();
    // no story reply bar on an ad
    expect(screen.queryByPlaceholderText("Send message")).toBeNull();
  });

  it("reports one impression after a second, once per serve", async () => {
    vi.useFakeTimers();
    open();
    await act(() => vi.advanceTimersByTimeAsync(900));
    expect(ads.event).not.toHaveBeenCalled();
    await act(() => vi.advanceTimersByTimeAsync(200));
    expect(ads.event).toHaveBeenCalledWith("serve-1", false);
    await act(() => vi.advanceTimersByTimeAsync(2000));
    expect(ads.event).toHaveBeenCalledTimes(1);
  });

  it("reports a click on the call to action", async () => {
    open();
    await userEvent.click(screen.getByRole("link", { name: "View Profile" }));
    expect(ads.event).toHaveBeenCalledWith("serve-1", true);
  });

  it("opens the look of a promoted post from the call to action", async () => {
    const stop = ad(2);
    stop.ad = {
      ...stop.ad!,
      kind: "promoted_post",
      cta: "view_look",
      post_id: "post-9",
    };
    const h = open({ username: stop.username, accounts: [stop] });
    await userEvent.click(
      screen.getByRole("button", { name: "Shop the Look" }),
    );
    expect(ads.event).toHaveBeenCalledWith("serve-2", true);
    expect(h.onOpenLook).toHaveBeenCalledWith("post-9");
  });

  it("the chip opens Why You See This Ad with the plain reasons", async () => {
    open();
    await userEvent.click(screen.getByRole("button", { name: "Sponsored" }));
    expect(await screen.findByText("You follow Atelier Zainab.")).toBeTruthy();
    expect(ads.why).toHaveBeenCalledWith("serve-1");
  });

  it("the menu offers Why, Hide and Report Ad; Hide leaves for the next stop", async () => {
    const h = open();
    await userEvent.click(screen.getByRole("button", { name: "Ad" }));
    expect(screen.getAllByRole("menuitem").map((i) => i.textContent)).toEqual([
      "Why Am I Seeing This",
      "Hide This Ad",
      "Report Ad",
    ]);
    await userEvent.click(
      screen.getByRole("menuitem", { name: "Hide This Ad" }),
    );
    expect(ads.hide).toHaveBeenCalledWith("serve-1");
    await vi.waitFor(() =>
      expect(h.onAdHidden).toHaveBeenCalledWith("serve-1"),
    );
    expect(h.onNavigate).toHaveBeenCalledWith("amara.designs");
  });

  it("steps to the neighbouring stops and never asks for the ad's stories", async () => {
    const h = open();
    await userEvent.keyboard("{ArrowRight}");
    expect(h.onAccountSeen).toHaveBeenCalledWith("ad:serve-1");
    expect(h.onNavigate).toHaveBeenCalledWith("amara.designs");
    await userEvent.keyboard("{ArrowLeft}");
    expect(h.onNavigate).toHaveBeenCalledWith("maisonbisi");
  });

  it("moves on by itself after the ad's six seconds", async () => {
    vi.useFakeTimers();
    const h = open();
    await act(() => vi.advanceTimersByTimeAsync(6200));
    expect(h.onNavigate).toHaveBeenCalledWith("amara.designs");
  });
});
