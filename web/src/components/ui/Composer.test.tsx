import { readFileSync } from "node:fs";
import { join } from "node:path";
// Composer: chat, comment and media variants on the glass pill.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { useRef, useState } from "react";
import { Composer, QUICK_REACTIONS } from "./Composer";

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

describe("Composer on the glass pill", () => {
  it("sits on FloatingBar, in the flow until docked", () => {
    render(<Composer {...props} />);
    const bar = screen.getByTestId("composer");
    expect(bar.tagName).toBe("FORM");
    expect(bar).toHaveClass("ap-glass");
    expect(bar).toHaveAttribute("data-variant", "chat");
    expect(screen.getByTestId("floating-bar-dock")).toHaveAttribute(
      "data-placement",
      "inline",
    );
  });

  it("docks where it is told", () => {
    render(<Composer {...props} placement="absolute" />);
    expect(screen.getByTestId("floating-bar-dock")).toHaveAttribute(
      "data-placement",
      "absolute",
    );
  });

  it("media is the dark glass and its field reads over the picture", () => {
    render(<Composer {...props} variant="media" />);
    const bar = screen.getByTestId("composer");
    expect(bar).toHaveClass("ap-glass-media");
    expect(screen.getByRole("textbox").className).toContain("text-on-media");
    expect(screen.queryByRole("button", { name: "Add a photo" })).toBeNull();
  });

  it("the field is a text area that takes Shift+Enter as a new line", async () => {
    const onSend = vi.fn();
    render(<Composer {...props} onSend={onSend} />);
    const field = screen.getByRole("textbox");
    expect(field.tagName).toBe("TEXTAREA");
    await userEvent.type(field, "one{Shift>}{Enter}{/Shift}two");
    expect(onSend).not.toHaveBeenCalled();
    expect(field).toHaveValue("one\ntwo");
    await userEvent.keyboard("{Enter}");
    expect(onSend).toHaveBeenCalledWith("one\ntwo", []);
  });

  it("grows with its text, capped by the token's line count in CSS", async () => {
    render(<Composer {...props} />);
    const field = screen.getByRole("textbox") as HTMLTextAreaElement;
    expect(field).toHaveClass("ap-composer-field");
    Object.defineProperty(field, "scrollHeight", {
      configurable: true,
      value: 88,
    });
    await userEvent.type(field, "a");
    expect(field.style.height).toBe("88px");
    const css = readFileSync(join(__dirname, "../../app/globals.css"), "utf8");
    expect(css).toContain(
      "var(--ap-layout-composer-max-lines) * var(--ap-type-body-line)",
    );
  });

  it("the send control is an accent-filled circle at the 44 px hit target", async () => {
    render(<Composer {...props} />);
    await userEvent.type(screen.getByRole("textbox"), "Hi");
    const send = screen.getByRole("button", { name: "Send" });
    expect(send).toHaveAttribute("data-tone", "filled");
    expect(send).toHaveAttribute("data-size", "md");
    expect(send).toHaveClass("size-11");
  });

  it("a locked composer takes no Enter and no reactions", async () => {
    const onSend = vi.fn();
    render(
      <Composer
        {...props}
        onSend={onSend}
        lockedReason="Messaging is restricted"
        reactions={QUICK_REACTIONS}
      />,
    );
    expect(screen.getByTestId("composer")).toHaveAttribute("data-locked");
    expect(screen.getByRole("button", { name: "React ❤️" })).toBeDisabled();
    await userEvent.type(screen.getByRole("textbox"), "x{Enter}");
    expect(onSend).not.toHaveBeenCalled();
  });

  it("an error shows above the field", () => {
    render(<Composer {...props} error="Couldn’t post your comment." />);
    expect(screen.getByRole("alert")).toHaveTextContent("Couldn’t post");
  });

  it("the reply chip names the person, with no preview when there is none", () => {
    render(<Composer {...props} replyingTo={{ name: "@kiki" }} />);
    expect(screen.getByTestId("reply-chip")).toHaveTextContent(
      "Replying to @kiki",
    );
  });

  describe("comment", () => {
    function Controlled({ onSend }: { onSend: (t: string) => void }) {
      const [draft, setDraft] = useState("");
      const ref = useRef<HTMLTextAreaElement>(null);
      return (
        <>
          <Composer
            variant="comment"
            value={draft}
            onValueChange={setDraft}
            onSend={(text) => {
              onSend(text);
              setDraft("");
            }}
            label="Add a comment"
            placeholder="Add a comment…"
            sendLabel="Post comment"
            maxLength={10}
            reactions={QUICK_REACTIONS}
            leading={<span data-testid="avatar" />}
            inputRef={ref}
          />
          <button type="button" onClick={() => ref.current?.focus()}>
            focus field
          </button>
        </>
      );
    }

    it("is a controlled field with its own labels and an avatar beside it", async () => {
      const onSend = vi.fn();
      render(<Controlled onSend={onSend} />);
      expect(screen.getByTestId("avatar")).toBeInTheDocument();
      expect(screen.queryByRole("button", { name: "Add a photo" })).toBeNull();
      expect(screen.queryByRole("button", { name: "Post comment" })).toBeNull();
      const field = screen.getByRole("textbox", { name: "Add a comment" });
      expect(field).toHaveAttribute("placeholder", "Add a comment…");
      await userEvent.type(field, "Lovely");
      await userEvent.click(
        screen.getByRole("button", { name: "Post comment" }),
      );
      expect(onSend).toHaveBeenCalledWith("Lovely");
      expect(field).toHaveValue("");
    });

    it("a quick reaction adds to the draft, up to the limit, and focuses the field", async () => {
      render(<Controlled onSend={vi.fn()} />);
      const field = screen.getByRole("textbox");
      await userEvent.click(screen.getByRole("button", { name: "React ❤️" }));
      expect(field).toHaveValue("❤️");
      expect(field).toHaveFocus();
      for (let i = 0; i < 8; i += 1)
        await userEvent.click(screen.getByRole("button", { name: "React 🔥" }));
      expect((field as HTMLTextAreaElement).value.length).toBeLessThanOrEqual(
        10,
      );
    });

    it("shares the ref with the caller", async () => {
      render(<Controlled onSend={vi.fn()} />);
      await userEvent.click(
        screen.getByRole("button", { name: "focus field" }),
      );
      expect(screen.getByRole("textbox")).toHaveFocus();
    });
  });
});
