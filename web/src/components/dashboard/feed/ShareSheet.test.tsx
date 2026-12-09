// Share This Outfit (C80): the designer is pinned first in the people list,
// Send posts the look as a card in a chat, and the link rows, Report and More
// sit below for outside apps.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post, Recipient } from "@/models";
import { ToastProvider } from "../toast-context";
import { pinDesigner, ShareSheet } from "./ShareSheet";

const create = vi.fn();
const recipients = vi.fn();
const copyText = vi.fn();
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: {
    create: (...a: unknown[]) => create(...a),
    recipients: (...a: unknown[]) => recipients(...a),
  },
}));
vi.mock("@/lib/copy-text", () => ({
  copyText: (...a: unknown[]) => copyText(...a),
}));
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: { sessions: vi.fn().mockResolvedValue({ items: [] }) },
  latestMeasurements: () => [],
}));
vi.mock("@/auth/AuthContext", () => ({
  useAuth: () => ({
    status: "signed_in",
    account: { id: "me", username: "kiki.adeyemi" },
  }),
}));

const person = (id: string, name: string): Recipient => ({
  account: {
    id,
    username: id,
    display_name: name,
    avatar_url: null,
    is_designer: false,
  },
});

function post(username = "amara.designs"): Post {
  return {
    id: "p1",
    designer: {
      id: "d1",
      username,
      display_name: "Amara Designs",
      avatar_url: null,
      verified: true,
    },
    caption: "A look",
    style_tags: [],
    base_price_cents: null,
    currency: "NGN",
    turnaround_days: 14,
    media: [],
    like_count: 0,
    comment_count: 0,
    liked: false,
    saved: false,
    created_at: new Date().toISOString(),
  };
}

function show(p: Post = post()) {
  return render(
    <ToastProvider>
      <ShareSheet post={p} onOpenChange={() => undefined} />
    </ToastProvider>,
  );
}

beforeEach(() => {
  vi.clearAllMocks();
  recipients.mockResolvedValue({
    items: [person("tunde", "Tunde Bello"), person("d1", "Amara Designs")],
  });
  create.mockResolvedValue({ id: "conv" });
});

describe("pinDesigner", () => {
  it("puts the designer first and lists each person once", () => {
    const rows = pinDesigner(post(), [
      person("tunde", "Tunde"),
      person("d1", "Amara"),
    ]);
    expect(rows.map((r) => r.account.id)).toEqual(["d1", "tunde"]);
    expect(rows[0]?.account.is_designer).toBe(true);
  });
});

describe("share sheet", () => {
  it("lists the designer first, then the people you follow", async () => {
    show();
    const rows = await screen.findAllByTestId("share-person");
    expect(within(rows[0]!).getByText("Designer")).toBeInTheDocument();
    expect(within(rows[1]!).getByText("Tunde Bello")).toBeInTheDocument();
    expect(rows).toHaveLength(2);
  });

  it("Send posts the look as a card and the row reads Sent", async () => {
    show();
    await userEvent.click(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    );
    expect(create).toHaveBeenCalledWith({
      members: ["tunde"],
      message: {
        kind: "shared_post",
        shared_ref: { type: "post", id: "p1" },
      },
    });
    expect(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    ).toHaveTextContent("Sent");
  });

  it("a failed send offers Try Again", async () => {
    create.mockRejectedValueOnce(new Error("x"));
    show();
    await userEvent.click(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    );
    expect(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    ).toHaveTextContent("Try Again");
  });

  it("a search lists the results with no pinned designer", async () => {
    recipients.mockResolvedValue({ items: [person("ada", "Ada Eze")] });
    show();
    await userEvent.type(screen.getByRole("searchbox"), "ada");
    expect(await screen.findByText("Ada Eze")).toBeInTheDocument();
    expect(screen.queryByText("Designer")).toBeNull();
  });

  it("Copy Link, Link + Measurements, Report Post and More sit below", async () => {
    show();
    const menu = screen.getByRole("menu", { name: "Share outside the app" });
    expect(
      within(menu)
        .getAllByRole("menuitem")
        .map((m) => m.textContent),
    ).toEqual([
      "Copy Link",
      "Copy Link + My Measurements",
      "Report Post",
      "More",
    ]);
    await userEvent.click(within(menu).getByText("Copy Link"));
    expect(copyText).toHaveBeenCalledWith(`${window.location.origin}/p/p1`);
  });

  it("never offers Report on your own look", () => {
    show(post("kiki.adeyemi"));
    expect(screen.queryByText("Report Post")).toBeNull();
  });
});
