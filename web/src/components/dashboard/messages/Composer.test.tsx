// Chat Composer: send, locked, reply chip, photo.
import { describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Composer } from "./Composer";

const props = { onSend: vi.fn(), onPhoto: vi.fn() };

describe("Composer", () => {
  it("shows no send control until there is text, then sends on Enter and clears", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    expect(screen.queryByRole("button", { name: "Send" })).toBeNull();
    const field = screen.getByRole("textbox", { name: "Message" });
    await userEvent.type(field, "Hello there{Enter}");
    expect(onSend).toHaveBeenCalledWith("Hello there");
    expect(field).toHaveValue("");
  });

  it("sends from the send control", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    await userEvent.type(screen.getByRole("textbox"), "Hi");
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(onSend).toHaveBeenCalledWith("Hi");
  });

  it("blank text is never sent", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    await userEvent.type(screen.getByRole("textbox"), "   {Enter}");
    expect(onSend).not.toHaveBeenCalled();
  });

  it("a locked chat shows its reason and takes nothing", () => {
    render(
      <Composer {...props} lockedReason="You’re no longer in this group" />,
    );
    const field = screen.getByRole("textbox");
    expect(field).toBeDisabled();
    expect(field).toHaveAttribute(
      "placeholder",
      "You’re no longer in this group",
    );
    expect(screen.getByRole("button", { name: "Add a photo" })).toBeDisabled();
  });

  it("the photo control reports", async () => {
    const onPhoto = vi.fn();
    render(<Composer {...props} onPhoto={onPhoto} />);
    await userEvent.click(screen.getByRole("button", { name: "Add a photo" }));
    expect(onPhoto).toHaveBeenCalledOnce();
  });

  it("a reply in progress shows the chip and can be cancelled", async () => {
    const onCancelReply = vi.fn();
    render(
      <Composer
        {...props}
        replyingTo={{ name: "Nneka Obi", preview: "Is it ivory?" }}
        onCancelReply={onCancelReply}
      />,
    );
    expect(screen.getByTestId("reply-chip")).toHaveTextContent(
      "Replying to Nneka Obi",
    );
    await userEvent.click(screen.getByRole("button", { name: "Cancel reply" }));
    expect(onCancelReply).toHaveBeenCalledOnce();
  });
});
