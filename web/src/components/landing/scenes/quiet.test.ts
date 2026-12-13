import { afterEach, describe, expect, it, vi } from "vitest";
import { QUIET_MS, pageIsQuiet, whenScrollQuiet } from "./quiet";

afterEach(() => vi.useRealTimers());

describe("whenScrollQuiet", () => {
  it("waits while the page scrolls and resolves after a quiet moment", async () => {
    vi.useFakeTimers();
    window.dispatchEvent(new Event("scroll"));
    expect(pageIsQuiet()).toBe(false);
    let done = false;
    void whenScrollQuiet().then(() => (done = true));
    await vi.advanceTimersByTimeAsync(QUIET_MS - 50);
    expect(done).toBe(false);
    window.dispatchEvent(new Event("scroll"));
    await vi.advanceTimersByTimeAsync(QUIET_MS - 50);
    expect(done).toBe(false);
    await vi.advanceTimersByTimeAsync(QUIET_MS);
    expect(done).toBe(true);
  });

  it("above the scenes waits for a real pause; once they are on screen the wait is cut short", async () => {
    vi.useFakeTimers();
    let near = false;
    let done = false;
    const keepScrolling = setInterval(
      () => window.dispatchEvent(new Event("scroll")),
      50,
    );
    void whenScrollQuiet(undefined, 400, () => near).then(() => (done = true));
    await vi.advanceTimersByTimeAsync(3000);
    expect(done).toBe(false);
    near = true;
    await vi.advanceTimersByTimeAsync(600);
    expect(done).toBe(true);
    clearInterval(keepScrolling);
  });

  it("waits while a finger is down, and lets go when the build is aborted", async () => {
    vi.useFakeTimers();
    window.dispatchEvent(new Event("touchstart"));
    const abort = new AbortController();
    let done = false;
    void whenScrollQuiet(abort.signal).then(() => (done = true));
    await vi.advanceTimersByTimeAsync(5 * QUIET_MS);
    expect(done).toBe(false);
    abort.abort();
    await vi.advanceTimersByTimeAsync(200);
    expect(done).toBe(true);
    window.dispatchEvent(new Event("touchend"));
  });
});
