// Test helper: an IntersectionObserver that records its sentinels, so a test
// can scroll the end of a list into view (`enter`) and check the margin.
import { act, waitFor } from "@testing-library/react";
import { vi } from "vitest";

interface Watch {
  callback: IntersectionObserverCallback;
  options: IntersectionObserverInit | undefined;
  target: Element | null;
  live: boolean;
}

export function stubIntersection() {
  const watches: Watch[] = [];
  class FakeObserver {
    private watch: Watch;
    constructor(
      callback: IntersectionObserverCallback,
      options?: IntersectionObserverInit,
    ) {
      this.watch = { callback, options, target: null, live: true };
      watches.push(this.watch);
    }
    observe(target: Element) {
      this.watch.target = target;
    }
    unobserve() {}
    disconnect() {
      this.watch.live = false;
    }
    takeRecords() {
      return [];
    }
  }
  vi.stubGlobal("IntersectionObserver", FakeObserver);
  const live = () => watches.filter((w) => w.live && w.target !== null);
  return {
    live,
    /**
     * Every live sentinel scrolls into view. A sentinel is watched from a passive effect, which React runs a
     * task after the commit that shows the rows, so a test that has just seen the rows waits for the watch first:
     * firing at once finds none under load and the page is never asked for.
     */
    enter: async () => {
      await waitFor(() => {
        if (live().length === 0) throw new Error("no sentinel is watched yet");
      });
      await act(() => {
        for (const w of live()) {
          w.callback(
            [
              {
                isIntersecting: true,
                target: w.target,
              } as IntersectionObserverEntry,
            ],
            w as unknown as IntersectionObserver,
          );
        }
      });
    },
  };
}
