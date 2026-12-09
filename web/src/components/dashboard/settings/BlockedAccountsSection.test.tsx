// Blocked Accounts (Privacy and Consent): every page read newest first,
// Unblock, the empty line and the error with Try Again.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor, within } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { ToastProvider } from "../toast-context";
import { BlockedAccountsSection } from "./BlockedAccountsSection";

vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: { blocked: vi.fn(), unblock: vi.fn() },
}));

const blocked = vi.mocked(moderationRepo.blocked);
const unblock = vi.mocked(moderationRepo.unblock);

const row = (username: string, name: string, at: string) => ({
  account: {
    id: `id-${username}`,
    username,
    display_name: name,
    avatar_url: null,
  },
  blocked_at: at,
});

function renderSection() {
  return render(
    <ToastProvider>
      <BlockedAccountsSection />
    </ToastProvider>,
  );
}

beforeEach(() => {
  blocked.mockReset();
  unblock.mockReset();
});

describe("BlockedAccountsSection", () => {
  it("reads every page and lists the accounts newest first", async () => {
    blocked
      .mockResolvedValueOnce({
        items: [row("noor", "Noor Atelier", "2026-12-05T10:00:00Z")],
        next_cursor: "p2",
      })
      .mockResolvedValueOnce({
        items: [row("kente", "Kente House", "2026-12-01T10:00:00Z")],
        next_cursor: null,
      });
    renderSection();
    const list = await screen.findByRole("list");
    expect(
      within(list)
        .getAllByRole("listitem")
        .map((li) => within(li).getByText(/^@/).textContent),
    ).toEqual(["@noor", "@kente"]);
    expect(blocked).toHaveBeenNthCalledWith(1, undefined);
    expect(blocked).toHaveBeenNthCalledWith(2, "p2");
  });

  it("Unblock unblocks the account and drops its row", async () => {
    blocked.mockResolvedValue({
      items: [
        row("noor", "Noor Atelier", "2026-12-05T10:00:00Z"),
        row("kente", "Kente House", "2026-12-01T10:00:00Z"),
      ],
      next_cursor: null,
    });
    unblock.mockResolvedValue(undefined);
    renderSection();
    await userEvent.click(
      await screen.findByRole("button", { name: "Unblock @noor" }),
    );
    expect(unblock).toHaveBeenCalledWith("noor");
    await waitFor(() => expect(screen.queryByText("@noor")).toBeNull());
    expect(screen.getByText("@kente")).toBeInTheDocument();
    expect(await screen.findByText("You unblocked @noor")).toBeInTheDocument();
  });

  it("a failed unblock keeps the row and says so", async () => {
    blocked.mockResolvedValue({
      items: [row("noor", "Noor Atelier", "2026-12-05T10:00:00Z")],
      next_cursor: null,
    });
    unblock.mockRejectedValue(new Error("offline"));
    renderSection();
    await userEvent.click(
      await screen.findByRole("button", { name: "Unblock @noor" }),
    );
    expect(
      await screen.findByText("Couldn’t unblock @noor. Try again."),
    ).toBeInTheDocument();
    expect(screen.getByText("@noor")).toBeInTheDocument();
  });

  it("nobody blocked says where blocks come from", async () => {
    blocked.mockResolvedValue({ items: [], next_cursor: null });
    renderSection();
    expect(
      await screen.findByText(/When you block someone from their profile/),
    ).toBeInTheDocument();
    expect(screen.queryByRole("button", { name: /Unblock/ })).toBeNull();
  });

  it("a failed read offers Try Again, which reloads", async () => {
    blocked.mockRejectedValueOnce(new Error("offline")).mockResolvedValueOnce({
      items: [row("noor", "Noor Atelier", "2026-12-05T10:00:00Z")],
      next_cursor: null,
    });
    renderSection();
    expect(
      await screen.findByText("Couldn’t load blocked accounts"),
    ).toBeInTheDocument();
    await userEvent.click(screen.getByRole("button", { name: /Try Again/ }));
    expect(await screen.findByText("@noor")).toBeInTheDocument();
  });
});
