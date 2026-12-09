import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { onBlockChange } from "@/controllers/block-events";
import { ToastProvider } from "../toast-context";
import { BlockDialog } from "./BlockDialog";

vi.mock("@/models/repositories/moderation-repo", () => ({
  moderationRepo: { block: vi.fn() },
}));

const block = vi.mocked(moderationRepo.block);

const TARGET = {
  username: "nnekaobi",
  name: "Nneka Obi",
  location: "Lagos",
};

function setup() {
  const onOpenChange = vi.fn();
  const onBlocked = vi.fn();
  render(
    <BlockDialog
      open
      onOpenChange={onOpenChange}
      target={TARGET}
      onBlocked={onBlocked}
    />,
  );
  return { onOpenChange, onBlocked };
}

beforeEach(() => {
  block.mockReset();
});

describe("BlockDialog", () => {
  it("says who, what blocking does and that they are not told", () => {
    setup();
    expect(
      screen.getByRole("dialog", { name: "Block Nneka Obi?" }),
    ).toBeInTheDocument();
    expect(screen.getByText("@nnekaobi · Lagos")).toBeInTheDocument();
    expect(
      screen.getByText(
        "They will not be able to message you, see your stories or find your profile. They will not be told that you blocked them.",
      ),
    ).toBeInTheDocument();
  });

  it("Block blocks the account, reports it and closes", async () => {
    block.mockResolvedValue(undefined);
    const { onOpenChange, onBlocked } = setup();
    fireEvent.click(screen.getByRole("button", { name: "Block Nneka Obi" }));
    await waitFor(() =>
      expect(block).toHaveBeenCalledWith("nnekaobi", {
        kind: "account",
        id: "nnekaobi",
      }),
    );
    await waitFor(() => expect(onBlocked).toHaveBeenCalledWith(TARGET));
    expect(onOpenChange).toHaveBeenCalledWith(false);
  });

  it("a block that lands announces itself to every listing screen and toasts", async () => {
    block.mockResolvedValue(undefined);
    const changes: unknown[] = [];
    const off = onBlockChange((c) => changes.push(c));
    render(
      <ToastProvider>
        <BlockDialog
          open
          onOpenChange={() => undefined}
          target={TARGET}
          from={{ kind: "reel", id: "reel-7" }}
        />
      </ToastProvider>,
    );
    fireEvent.click(screen.getByRole("button", { name: "Block Nneka Obi" }));
    await waitFor(() =>
      expect(changes).toEqual([{ username: "nnekaobi", blocked: true }]),
    );
    expect(block).toHaveBeenCalledWith("nnekaobi", {
      kind: "reel",
      id: "reel-7",
    });
    expect(
      await screen.findByText("You blocked @nnekaobi"),
    ).toBeInTheDocument();
    off();
  });

  it("a failed block announces nothing", async () => {
    block.mockRejectedValue(new Error("offline"));
    const changes: unknown[] = [];
    const off = onBlockChange((c) => changes.push(c));
    setup();
    fireEvent.click(screen.getByRole("button", { name: "Block Nneka Obi" }));
    expect(
      await screen.findByText("Couldn’t block this account"),
    ).toBeInTheDocument();
    expect(changes).toEqual([]);
    off();
  });

  it("reads Blocking… and stays shut while it works", () => {
    block.mockReturnValue(new Promise(() => {}));
    setup();
    fireEvent.click(screen.getByRole("button", { name: "Block Nneka Obi" }));
    expect(screen.getByRole("button", { name: "Blocking…" })).toBeDisabled();
  });

  it("a failure shows the error row and Try Again blocks once more", async () => {
    block.mockRejectedValueOnce(new Error("offline"));
    const { onBlocked } = setup();
    fireEvent.click(screen.getByRole("button", { name: "Block Nneka Obi" }));
    expect(await screen.findByRole("alert")).toHaveTextContent(
      "Couldn’t block this account",
    );
    expect(onBlocked).not.toHaveBeenCalled();
    block.mockResolvedValueOnce(undefined);
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    await waitFor(() => expect(onBlocked).toHaveBeenCalledTimes(1));
  });

  it("Cancel closes without blocking", () => {
    const { onOpenChange } = setup();
    fireEvent.click(screen.getByRole("button", { name: "Cancel" }));
    expect(onOpenChange).toHaveBeenCalledWith(false);
    expect(block).not.toHaveBeenCalled();
  });
});
