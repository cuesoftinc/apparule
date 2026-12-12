// Share This Outfit (C80): the designer is pinned first in the people list,
// Send posts the look as a card in a chat, and the link rows, Report and More
// sit below for outside apps.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import type { Post, Recipient } from "@/models";
import { ToastProvider } from "../toast-context";
import { pinDesigner, ShareSheet } from "./ShareSheet";

const create = vi.fn();
const recipients = vi.fn();
const copyText = vi.fn();
const send = vi.fn();
vi.mock("@/models/repositories/messages-repo", () => ({
  messagesRepo: {
    create: (...a: unknown[]) => create(...a),
    recipients: (...a: unknown[]) => recipients(...a),
    send: (...a: unknown[]) => send(...a),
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
  send.mockResolvedValue({});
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

describe("Send To", () => {
  it("pins the designer under Designer, then People You Follow", async () => {
    show();
    await waitFor(() =>
      expect(screen.getAllByTestId("share-person")).toHaveLength(2),
    );
    const rows = screen.getAllByTestId("share-person");
    expect(screen.getByText("Designer", { selector: "p" })).toBeInTheDocument();
    expect(screen.getByText("People You Follow")).toBeInTheDocument();
    expect(within(rows[0]!).getByText("Designer")).toBeInTheDocument();
    expect(within(rows[1]!).getByText("@tunde")).toBeInTheDocument();
  });

  it("a pick gets a check and a chip, and swaps the link rows for Note and Send", async () => {
    show();
    expect(screen.getByText("Share Link")).toBeInTheDocument();
    await userEvent.click(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    );
    expect(screen.getByTestId("person-chip")).toHaveTextContent("Tunde Bello");
    expect(
      screen.getByRole("button", { name: "Send to Tunde Bello" }),
    ).toHaveAttribute("aria-pressed", "true");
    expect(screen.queryByText("Share Link")).toBeNull();
    expect(screen.getByLabelText("Note")).toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Send" })).toBeInTheDocument();
  });

  it("Send posts the look as a card to each pick, then the note", async () => {
    show();
    await userEvent.click(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    );
    await userEvent.click(
      screen.getByRole("button", { name: "Send to Amara Designs" }),
    );
    await userEvent.type(screen.getByLabelText("Note"), "Love this");
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(create).toHaveBeenCalledTimes(2);
    expect(create).toHaveBeenCalledWith({
      members: ["tunde"],
      message: { kind: "shared_post", shared_ref: { type: "post", id: "p1" } },
    });
    expect(send).toHaveBeenCalledWith(
      "conv",
      { kind: "text", body: "Love this" },
      expect.any(String),
    );
    expect(send).toHaveBeenCalledTimes(2);
  });

  it("a failed send keeps the person picked and says so", async () => {
    create.mockRejectedValueOnce(new Error("x"));
    show();
    await userEvent.click(
      await screen.findByRole("button", { name: "Send to Tunde Bello" }),
    );
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t send to everyone",
    );
    expect(screen.getByTestId("person-chip")).toBeInTheDocument();
  });

  it("the filter shows designers only", async () => {
    show();
    await screen.findAllByTestId("share-person");
    await userEvent.click(
      screen.getByRole("button", { name: "Show designers only" }),
    );
    expect(screen.getAllByTestId("share-person")).toHaveLength(1);
  });

  it("a search lists Results with no pinned designer", async () => {
    recipients.mockResolvedValue({ items: [person("ada", "Ada Eze")] });
    show();
    await userEvent.type(screen.getByRole("searchbox"), "ada");
    expect(await screen.findByText("Ada Eze")).toBeInTheDocument();
    expect(screen.getByText("Results")).toBeInTheDocument();
    expect(screen.queryByText("Designer", { selector: "p" })).toBeNull();
  });

  it("Share Link copies the permalink; Report and More are not on this card", async () => {
    show();
    await userEvent.click(screen.getByText("Share Link"));
    expect(copyText).toHaveBeenCalledWith(`${window.location.origin}/p/p1`);
    expect(screen.queryByText("Report Post")).toBeNull();
  });
});

describe("Share Link + My Measurements", () => {
  it("says only the link was copied when nothing is measured", async () => {
    show();
    await userEvent.click(
      await screen.findByTestId("share-link-with-measurements"),
    );
    expect(copyText).toHaveBeenCalledWith(expect.not.stringContaining("\n"));
    expect(
      await screen.findByText("Link copied. You have no measurements yet"),
    ).toBeInTheDocument();
  });
});
