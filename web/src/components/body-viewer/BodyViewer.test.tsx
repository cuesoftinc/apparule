import { afterEach, describe, expect, it, vi } from "vitest";
import { act, fireEvent, render, screen } from "@testing-library/react";

vi.mock("next/dynamic", () => ({
  default: () =>
    function Canvas({
      onLoadingChange,
    }: {
      onLoadingChange?: (loading: boolean) => void;
    }) {
      onLoadingChange?.(true);
      return <div data-testid="canvas" />;
    },
}));

import { BodyViewer, VIEWER_WAIT_MS } from "./BodyViewer";

const props = { modelUrl: "/m.glb", hdriUrl: "/e.hdr" };

afterEach(() => vi.useRealTimers());

describe("BodyViewer", () => {
  it("calls off a stage that never finishes loading and offers Try Again", async () => {
    vi.useFakeTimers();
    render(<BodyViewer {...props} />);
    expect(screen.getByTestId("canvas")).toBeInTheDocument();
    await act(() => vi.advanceTimersByTimeAsync(VIEWER_WAIT_MS + 100));
    expect(screen.getByTestId("body-viewer-stuck")).toHaveTextContent(
      "Taking Longer Than Usual",
    );
    expect(screen.queryByTestId("canvas")).not.toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(screen.getByTestId("canvas")).toBeInTheDocument();
  });
});
