// @vitest-environment jsdom
import { act, render } from "@testing-library/react";
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { RunwayEvents } from "./RunwayEvents";
import { RUNWAY_EVENTS } from "./runway-events";

const fetched: string[] = [];

// jsdom has no layout: the stage reads as scrolled to the top of the track
vi.mock("./scenes/sceneManager", async (importOriginal) => ({
  ...(await importOriginal<typeof import("./scenes/sceneManager")>()),
  sceneProgress: () => 0,
}));

function stubScreen(opts: { reduced: boolean; portrait: boolean }) {
  vi.stubGlobal("matchMedia", (query: string) => ({
    matches: /reduced-motion/.test(query)
      ? opts.reduced
      : /orientation: portrait/.test(query)
        ? opts.portrait
        : false,
    addEventListener() {},
    removeEventListener() {},
  }));
}

describe("which walks the pinned stage loads", () => {
  beforeEach(() => {
    fetched.length = 0;
    vi.useFakeTimers();
    vi.stubGlobal(
      "fetch",
      vi.fn((url: string) => {
        fetched.push(url);
        return Promise.reject(new Error("no network in a test"));
      }),
    );
    vi.stubGlobal(
      "IntersectionObserver",
      class {
        constructor(cb: (e: { isIntersecting: boolean }[]) => void) {
          setTimeout(() => cb([{ isIntersecting: true }]), 0);
        }
        observe() {}
        disconnect() {}
        unobserve() {}
      },
    );
  });
  afterEach(() => {
    vi.useRealTimers();
    vi.unstubAllGlobals();
  });

  async function settle() {
    await act(async () => {
      await vi.advanceTimersByTimeAsync(200);
    });
  }

  it("fetches only the first show's wide walk and its neighbour's on a wide screen", async () => {
    stubScreen({ reduced: false, portrait: false });
    render(<RunwayEvents />);
    await settle();
    expect(fetched).toHaveLength(2);
    expect(fetched[0]).toContain(`/${RUNWAY_EVENTS[0].art}-wide-`);
    expect(fetched[1]).toContain(`/${RUNWAY_EVENTS[1].art}-wide-`);
  });

  it("fetches the portrait walks on a portrait screen", async () => {
    stubScreen({ reduced: false, portrait: true });
    render(<RunwayEvents />);
    await settle();
    expect(fetched).toHaveLength(2);
    for (const url of fetched) expect(url).not.toContain("-wide-");
    expect(fetched[0]).toContain(RUNWAY_EVENTS[0].clip.id);
  });

  it("fetches no walk under Reduce Motion", async () => {
    stubScreen({ reduced: true, portrait: false });
    render(<RunwayEvents />);
    await settle();
    expect(fetched).toEqual([]);
  });
});
