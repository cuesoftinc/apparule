import { describe, expect, it, vi } from "vitest";
import { act, render, screen } from "@testing-library/react";
import userEvent from "@testing-library/user-event";
import { Toast } from "./Toast";
import { ToastProvider, useToasts } from "../dashboard/toast-context";

describe("Toast (§8.2)", () => {
  // C91: the web takes the iOS shapes, so every toast is the iOS glass pill
  // (Figma Toast 1148:4248), never the Android ink bar.
  it.each(["success", "error", "neutral"] as const)(
    "a %s toast is the glass pill with its icon",
    (kind) => {
      render(<Toast kind={kind} message="Look shared" autoDismissMs={0} />);
      const toast = screen.getByRole("status");
      const cls = toast.className;
      expect(cls).toContain("rounded-[26px]");
      expect(cls).toContain("backdrop-blur-[12px]");
      expect(cls).toMatch(/\bbg-bg\/72\b/);
      expect(cls).toContain("border-border");
      expect(cls).not.toMatch(/\bbg-text\b/);
      expect(toast.querySelector("svg")).not.toBeNull();
    },
  );

  it("an action reads in the accent with hover and pressed states", () => {
    render(
      <Toast
        message="Reposted"
        action={{ label: "Undo", onClick: () => {} }}
        autoDismissMs={0}
      />,
    );
    const undo = screen.getByRole("button", { name: "Undo" });
    expect(undo.className).toContain("text-accent-pressed");
    expect(undo.className).toContain("hover:bg-hover");
    expect(undo.className).toContain("active:bg-pressed");
    expect(undo.className).toContain("cursor-pointer");
  });

  it("error+retry re-toasts with a Retry action (MI-18)", async () => {
    const onRetry = vi.fn();
    render(
      <Toast
        kind="error"
        message="Couldn't like"
        onRetry={onRetry}
        autoDismissMs={0}
      />,
    );
    await userEvent.click(screen.getByRole("button", { name: "Retry" }));
    expect(onRetry).toHaveBeenCalledOnce();
  });

  it("renders a trailing link action (MI-3 first save)", () => {
    render(
      <Toast
        kind="success"
        message="Saved to your looks"
        link={{ href: "/dashboard/kiki.adeyemi", label: "View" }}
        autoDismissMs={0}
      />,
    );
    expect(screen.getByRole("link", { name: "View" })).toHaveAttribute(
      "href",
      "/dashboard/kiki.adeyemi",
    );
  });

  it("auto-dismisses after 3s by default", () => {
    vi.useFakeTimers();
    const onDismiss = vi.fn();
    render(<Toast message="bye" onDismiss={onDismiss} />);
    act(() => {
      vi.advanceTimersByTime(3000);
    });
    expect(onDismiss).toHaveBeenCalledOnce();
    vi.useRealTimers();
  });

  it("a toast with an action stays until 6s", () => {
    vi.useFakeTimers();
    const onDismiss = vi.fn();
    render(
      <Toast
        kind="success"
        message="Saved to your looks"
        link={{ href: "/dashboard/kiki.adeyemi", label: "View" }}
        onDismiss={onDismiss}
      />,
    );
    act(() => {
      vi.advanceTimersByTime(5900);
    });
    expect(onDismiss).not.toHaveBeenCalled();
    act(() => {
      vi.advanceTimersByTime(100);
    });
    expect(onDismiss).toHaveBeenCalledOnce();
    vi.useRealTimers();
  });

  it("a re-render with a new onDismiss does not restart the timer", () => {
    vi.useFakeTimers();
    const first = vi.fn();
    const second = vi.fn();
    const { rerender } = render(<Toast message="bye" onDismiss={first} />);
    act(() => {
      vi.advanceTimersByTime(2000);
    });
    rerender(<Toast message="bye" onDismiss={second} />);
    act(() => {
      vi.advanceTimersByTime(1000);
    });
    expect(first).not.toHaveBeenCalled();
    expect(second).toHaveBeenCalledOnce();
    vi.useRealTimers();
  });

  it("the host removes an action toast after 6s even as it re-renders", () => {
    vi.useFakeTimers();
    function Trigger({ tick }: { tick: number }) {
      const { showToast } = useToasts();
      return (
        <button
          type="button"
          data-tick={tick}
          onClick={() =>
            showToast({
              kind: "success",
              message: "Reposted",
              action: { label: "Undo", onClick: () => {} },
            })
          }
        >
          go
        </button>
      );
    }
    const { rerender } = render(
      <ToastProvider>
        <Trigger tick={0} />
      </ToastProvider>,
    );
    act(() => {
      screen.getByRole("button", { name: "go" }).click();
    });
    expect(screen.getByText("Reposted")).toBeInTheDocument();
    for (let tick = 1; tick <= 5; tick += 1) {
      act(() => {
        vi.advanceTimersByTime(1000);
      });
      rerender(
        <ToastProvider>
          <Trigger tick={tick} />
        </ToastProvider>,
      );
    }
    expect(screen.getByText("Reposted")).toBeInTheDocument();
    act(() => {
      vi.advanceTimersByTime(1000);
    });
    expect(screen.queryByText("Reposted")).not.toBeInTheDocument();
    vi.useRealTimers();
  });
});
