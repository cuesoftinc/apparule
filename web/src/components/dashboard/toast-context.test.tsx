// The toast host never stacks two identical toasts: repost, undo by tapping
// the control again and repost inside the 6 s an action toast stays up showed
// two "Reposted · Undo" pills (7 Dec 2026 walk). The newer one replaces the
// one on screen; different toasts still stack, at most three.
import { act, render, screen } from "@testing-library/react";
import { useEffect } from "react";
import { describe, expect, it } from "vitest";
import { ToastProvider, useToasts, type ToastInput } from "./toast-context";

const host: { show: (input: ToastInput) => void } = { show: () => undefined };
const show = (input: ToastInput) => host.show(input);

function Probe() {
  const { showToast } = useToasts();
  useEffect(() => {
    host.show = showToast;
  }, [showToast]);
  return null;
}

const toasts = () => document.querySelectorAll("[data-toast]");

describe("toast host", () => {
  it("replaces a toast the same as one on screen", () => {
    render(
      <ToastProvider>
        <Probe />
      </ToastProvider>,
    );
    const reposted = {
      kind: "neutral" as const,
      message: "Reposted",
      action: { label: "Undo", onClick: () => undefined },
    };
    act(() => show(reposted));
    act(() => show({ ...reposted, action: { ...reposted.action } }));
    expect(toasts()).toHaveLength(1);
    expect(screen.getByText("Reposted")).toBeInTheDocument();
  });

  it("stacks different toasts, at most three", () => {
    render(
      <ToastProvider>
        <Probe />
      </ToastProvider>,
    );
    act(() => show({ message: "Reposted" }));
    act(() => show({ kind: "error", message: "Couldn't save the post" }));
    act(() => show({ message: "Link copied" }));
    act(() => show({ message: "Saved to your looks" }));
    expect(toasts()).toHaveLength(3);
  });
});
