// Chat Composer: send, locked, reply chip, photo.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Composer } from "./Composer";

const props = { onSend: vi.fn() };

const photo = (name = "fabric.jpg", type = "image/jpeg", size = 1024) =>
  new File([new Uint8Array(size)], name, { type });

beforeEach(() => {
  URL.createObjectURL = vi.fn(() => "blob:preview");
  URL.revokeObjectURL = vi.fn();
});

describe("Composer", () => {
  it("shows no send control until there is text, then sends on Enter and clears", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    expect(screen.queryByRole("button", { name: "Send" })).toBeNull();
    const field = screen.getByRole("textbox", { name: "Message" });
    await userEvent.type(field, "Hello there{Enter}");
    expect(onSend).toHaveBeenCalledWith("Hello there", []);
    expect(field).toHaveValue("");
  });

  it("sends from the send control", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    await userEvent.type(screen.getByRole("textbox"), "Hi");
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(onSend).toHaveBeenCalledWith("Hi", []);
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

  it("chosen photos are staged, can be removed and go with the text", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    const input = screen.getByLabelText("Choose photos");
    const a = photo("a.jpg");
    const b = photo("b.png", "image/png");
    await userEvent.upload(input, [a, b]);
    expect(
      screen.getByTestId("staged-photos").querySelectorAll("li"),
    ).toHaveLength(2);

    await userEvent.click(
      screen.getByRole("button", { name: "Remove photo 1" }),
    );
    expect(
      screen.getByTestId("staged-photos").querySelectorAll("li"),
    ).toHaveLength(1);

    await userEvent.type(screen.getByRole("textbox"), "the fabric");
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(onSend).toHaveBeenCalledWith("the fabric", [b]);
    expect(screen.queryByTestId("staged-photos")).toBeNull();
  });

  it("photos alone can be sent, and the picker opens from the camera button", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    const click = vi.spyOn(
      screen.getByLabelText("Choose photos") as HTMLInputElement,
      "click",
    );
    await userEvent.click(screen.getByRole("button", { name: "Add a photo" }));
    expect(click).toHaveBeenCalledOnce();
    const a = photo();
    await userEvent.upload(screen.getByLabelText("Choose photos"), a);
    await userEvent.click(screen.getByRole("button", { name: "Send" }));
    expect(onSend).toHaveBeenCalledWith("", [a]);
  });

  it("refuses a wrong type, an oversize file and an eleventh photo", async () => {
    const user = userEvent.setup({ applyAccept: false });
    const onPhotoRejected = vi.fn();
    render(<Composer {...props} onPhotoRejected={onPhotoRejected} />);
    const input = screen.getByLabelText("Choose photos");
    await user.upload(input, [
      new File(["x"], "doc.pdf", { type: "application/pdf" }),
    ]);
    expect(onPhotoRejected).toHaveBeenLastCalledWith(
      "Photos must be JPEG, PNG or WebP.",
    );
    await user.upload(
      input,
      photo("big.jpg", "image/jpeg", 10 * 1024 * 1024 + 1),
    );
    expect(onPhotoRejected).toHaveBeenLastCalledWith(
      "Photos must be 10 MB or smaller.",
    );
    await user.upload(
      input,
      Array.from({ length: 11 }, (_, i) => photo(`p${i}.jpg`)),
    );
    expect(onPhotoRejected).toHaveBeenLastCalledWith(
      "You can send up to 10 photos in one message.",
    );
    expect(
      screen.getByTestId("staged-photos").querySelectorAll("li"),
    ).toHaveLength(10);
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
