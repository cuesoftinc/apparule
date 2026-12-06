import { afterEach, describe, expect, it, vi } from "vitest";
import { webglAvailable } from "./webgl";

describe("webglAvailable", () => {
  afterEach(() => vi.restoreAllMocks());

  it("releases the probe context", () => {
    const loseContext = vi.fn();
    const gl = { getExtension: vi.fn(() => ({ loseContext })) };
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(
      gl as unknown as RenderingContext,
    );
    expect(webglAvailable()).toBe(true);
    expect(gl.getExtension).toHaveBeenCalledWith("WEBGL_lose_context");
    expect(loseContext).toHaveBeenCalledOnce();
  });

  it("is false without a context", () => {
    vi.spyOn(HTMLCanvasElement.prototype, "getContext").mockReturnValue(null);
    expect(webglAvailable()).toBe(false);
  });
});
