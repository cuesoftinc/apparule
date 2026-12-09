import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { StoryTrayItem } from "@/models";
import { StoryTray } from "./StoryTray";

const account = (username: string, display_name: string) => ({
  username,
  display_name,
  avatar_url: null,
});
const items: StoryTrayItem[] = [
  {
    account: account("tunde.o", "Tunde"),
    unseen: false,
    latest_at: "2026-12-06T08:00:00Z",
    has_live: false,
  },
  {
    account: account("maisonbisi", "Maison Bisi"),
    unseen: true,
    latest_at: "2026-12-06T09:00:00Z",
    has_live: true,
  },
  {
    account: account("amara.designs", "Amara Designs"),
    unseen: true,
    latest_at: "2026-12-06T10:00:00Z",
    has_live: false,
  },
];
const viewer = { display_name: "Kiki Adeyemi", avatar_url: null };

function tray(over: Partial<Parameters<typeof StoryTray>[0]> = {}) {
  return render(
    <StoryTray
      viewer={viewer}
      items={items}
      loading={false}
      error={false}
      onOpen={() => {}}
      onOpenOwn={() => {}}
      {...over}
    />,
  );
}

describe("StoryTray (Figma Story Tray: Default, Loading, Empty; error hides)", () => {
  it("leads with the live ring, then Your Story, then the rest", () => {
    tray();
    const labels = screen
      .getAllByRole("button")
      .map((b) => b.getAttribute("aria-label"));
    expect(labels).toEqual([
      "Maison Bisi, live, new story",
      "Add to your story",
      "Tunde",
      "Amara Designs, new story",
    ]);
  });

  it("opens a ring and reports whether the own ring has a story", async () => {
    const onOpen = vi.fn();
    const onOpenOwn = vi.fn();
    tray({ onOpen, onOpenOwn });
    await userEvent.click(screen.getByRole("button", { name: /Amara/ }));
    expect(onOpen).toHaveBeenCalledWith(items[2]);
    await userEvent.click(
      screen.getByRole("button", { name: "Add to your story" }),
    );
    expect(onOpenOwn).toHaveBeenCalledWith(false);
  });

  it("an own entry means the own ring opens the viewer", async () => {
    const onOpenOwn = vi.fn();
    tray({
      onOpenOwn,
      items: [
        {
          account: account("kiki.adeyemi", "Kiki"),
          unseen: false,
          latest_at: "2026-12-06T07:00:00Z",
          has_live: false,
          own: true,
        },
      ],
    });
    await userEvent.click(screen.getByRole("button", { name: "Your story" }));
    expect(onOpenOwn).toHaveBeenCalledWith(true);
  });

  it("empty: only Your Story and the follow hint", () => {
    tray({ items: [] });
    expect(
      screen.getByText("Follow designers to see their stories here"),
    ).toBeInTheDocument();
    expect(screen.getAllByRole("button")).toHaveLength(1);
  });

  it("loading: five skeleton rings; error: nothing", () => {
    const { container, rerender } = tray({ loading: true });
    expect(screen.getByTestId("story-tray-loading")).toBeInTheDocument();
    expect(container.querySelectorAll('[data-kind="avatar"]')).toHaveLength(5);
    rerender(
      <StoryTray
        viewer={viewer}
        items={[]}
        loading={false}
        error
        onOpen={() => {}}
        onOpenOwn={() => {}}
      />,
    );
    expect(container).toBeEmptyDOMElement();
  });

  it("labels a sponsored ring Sponsored and opens it", async () => {
    const onOpen = vi.fn();
    const sponsored: StoryTrayItem = {
      account: account("atelier.zainab", "Atelier Zainab"),
      unseen: true,
      latest_at: "2026-12-06T10:00:00Z",
      has_live: false,
      sponsored: {
        serve_id: "serve-1",
        label: "Sponsored",
        advertiser: account("atelier.zainab", "Atelier Zainab"),
        expires_at: "2026-12-07T00:00:00Z",
        media_url: "/demo/outfit-w01.jpg",
      },
    };
    tray({ items: [...items, sponsored], onOpen });
    const ring = screen.getByRole("button", {
      name: "Atelier Zainab, Sponsored",
    });
    expect(ring.textContent).toContain("Sponsored");
    expect(ring.textContent).not.toContain("Atelier Zainab");
    await userEvent.click(ring);
    expect(onOpen).toHaveBeenCalledWith(sponsored);
  });

  it("an ad alone does not hide the follow hint", () => {
    const sponsored: StoryTrayItem = {
      account: account("atelier.zainab", "Atelier Zainab"),
      unseen: true,
      latest_at: "2026-12-06T10:00:00Z",
      has_live: false,
      sponsored: {
        serve_id: "serve-1",
        label: "Sponsored",
        advertiser: account("atelier.zainab", "Atelier Zainab"),
        expires_at: "2026-12-07T00:00:00Z",
      },
    };
    tray({ items: [sponsored] });
    expect(
      screen.getByText("Follow designers to see their stories here"),
    ).toBeTruthy();
  });
});
