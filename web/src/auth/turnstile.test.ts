import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

let mod: typeof import("./turnstile");

beforeEach(async () => {
  vi.resetModules();
  delete window.turnstile;
  document.head.innerHTML = "";
  mod = await import("./turnstile");
});

afterEach(() => {
  delete window.turnstile;
});

function scripts() {
  return document.head.querySelectorAll(
    `script[src="${mod.TURNSTILE_SCRIPT_URL}"]`,
  );
}

describe("loadTurnstile", () => {
  it("loads the script once and resolves the API it defines", async () => {
    const first = mod.loadTurnstile();
    const second = mod.loadTurnstile();
    expect(scripts()).toHaveLength(1);
    const api = { render: vi.fn(), reset: vi.fn(), remove: vi.fn() };
    window.turnstile = api;
    (scripts()[0] as HTMLScriptElement).onload?.(new Event("load"));
    await expect(first).resolves.toBe(api);
    await expect(second).resolves.toBe(api);
  });

  it("resolves at once when the API is already there", async () => {
    const api = { render: vi.fn(), reset: vi.fn(), remove: vi.fn() };
    window.turnstile = api;
    await expect(mod.loadTurnstile()).resolves.toBe(api);
    expect(scripts()).toHaveLength(0);
  });

  it("rejects when the script cannot load, and tries again next time", async () => {
    const failed = mod.loadTurnstile();
    (scripts()[0] as HTMLScriptElement).onerror?.(new Event("error"));
    await expect(failed).rejects.toThrow(/could not load/);
    expect(scripts()).toHaveLength(0);
    const again = mod.loadTurnstile();
    expect(scripts()).toHaveLength(1);
    window.turnstile = { render: vi.fn(), reset: vi.fn(), remove: vi.fn() };
    (scripts()[0] as HTMLScriptElement).onload?.(new Event("load"));
    await expect(again).resolves.toBe(window.turnstile);
  });

  it("rejects when the script loads without defining the API", async () => {
    const pending = mod.loadTurnstile();
    (scripts()[0] as HTMLScriptElement).onload?.(new Event("load"));
    await expect(pending).rejects.toThrow(/did not start/);
  });

  it("renders with the action the API checks", () => {
    expect(mod.TURNSTILE_ACTION).toBe("email-code");
  });
});
