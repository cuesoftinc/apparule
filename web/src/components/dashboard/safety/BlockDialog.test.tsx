import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen, waitFor } from "@testing-library/react";
import { moderationRepo } from "@/models/repositories/moderation-repo";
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
    await waitFor(() => expect(block).toHaveBeenCalledWith("nnekaobi"));
    await waitFor(() => expect(onBlocked).toHaveBeenCalledWith(TARGET));
    expect(onOpenChange).toHaveBeenCalledWith(false);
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
