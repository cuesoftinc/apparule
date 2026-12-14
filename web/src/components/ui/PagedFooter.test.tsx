// PagedFooter: the next page is asked for as the sentinel nears the screen, a
// skeleton shows while it loads, Try Again after a failure, nothing at the end.
import { afterEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import { PagedFooter } from "./PagedFooter";
import { stubIntersection } from "./test-intersection";

afterEach(() => vi.unstubAllGlobals());

const base = {
  hasMore: true,
  loading: false,
  failed: false,
  onLoadMore: vi.fn(),
  skeleton: <div data-testid="rows" />,
};

describe("PagedFooter", () => {
  it("asks for the next page when the sentinel is about a screen away", async () => {
    const watch = stubIntersection();
    const onLoadMore = vi.fn();
    render(<PagedFooter {...base} onLoadMore={onLoadMore} />);
    expect(watch.live()[0]?.options?.rootMargin).toBe("0px 0px 100% 0px");
    await watch.enter();
    expect(onLoadMore).toHaveBeenCalledTimes(1);
  });

  it("a thread's start sentinel watches the top edge", () => {
    const watch = stubIntersection();
    render(<PagedFooter {...base} edge="start" />);
    expect(watch.live()[0]?.options?.rootMargin).toBe("100% 0px 0px 0px");
  });

  it("shows the skeleton while loading, no spinner, and stops watching", () => {
    const watch = stubIntersection();
    render(<PagedFooter {...base} loading />);
    expect(screen.getByTestId("rows")).toBeInTheDocument();
    expect(screen.queryByRole("status")).toBeNull();
    expect(watch.live()).toHaveLength(0);
  });

  it("shows Try Again after a failure and calls for the page again", () => {
    const onLoadMore = vi.fn();
    stubIntersection();
    render(<PagedFooter {...base} failed onLoadMore={onLoadMore} />);
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    expect(onLoadMore).toHaveBeenCalledTimes(1);
  });

  it("shows nothing at the end of the list", () => {
    stubIntersection();
    const { container } = render(<PagedFooter {...base} hasMore={false} />);
    expect(container).toBeEmptyDOMElement();
  });
});
