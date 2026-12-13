import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { useKitDownloads } from "./use-kit-downloads";

const start = vi.fn();
vi.mock("@/lib/download", () => ({
  DOWNLOAD_GAP_MS: 0,
  startDownload: (...a: unknown[]) => start(...a),
}));
const kitFile = vi.fn();
const kitDownloads = vi.fn();
vi.mock("@/models/repositories/trade-repo", () => ({
  pressRepo: {
    kitFile: (...a: unknown[]) => kitFile(...a),
    kitDownloads: (...a: unknown[]) => kitDownloads(...a),
  },
}));

beforeEach(() => vi.clearAllMocks());

describe("useKitDownloads", () => {
  it("asks for a fresh address for one file and downloads it under its name", async () => {
    kitFile.mockResolvedValue({
      id: "i1",
      url: "https://f/1",
      filename: "photo-01.jpg",
    });
    const { result } = renderHook(() => useKitDownloads("k1"));
    await act(async () => {
      expect(await result.current.one("i1")).toBe(true);
    });
    expect(kitFile).toHaveBeenCalledWith("k1", "i1");
    expect(start).toHaveBeenCalledWith("https://f/1", "photo-01.jpg");
    expect(result.current.busy).toBeNull();
  });

  it("downloads every file of the kit in order", async () => {
    kitDownloads.mockResolvedValue({
      files: [
        { id: "a", url: "https://f/a", filename: "photo-01.jpg" },
        { id: "b", url: "https://f/b", filename: "lookbook-01.jpg" },
      ],
    });
    const { result } = renderHook(() => useKitDownloads("k1"));
    await act(async () => {
      await result.current.all();
    });
    expect(start.mock.calls).toEqual([
      ["https://f/a", "photo-01.jpg"],
      ["https://f/b", "lookbook-01.jpg"],
    ]);
  });

  it("reports a refusal and downloads nothing", async () => {
    kitDownloads.mockRejectedValue(new Error("403"));
    const { result } = renderHook(() => useKitDownloads("k1"));
    await act(async () => {
      expect(await result.current.all()).toBe(false);
    });
    expect(result.current.failed).toBe(true);
    expect(start).not.toHaveBeenCalled();
  });

  it("does nothing without a kit", async () => {
    const { result } = renderHook(() => useKitDownloads(undefined));
    await act(async () => {
      expect(await result.current.all()).toBe(false);
    });
    expect(kitDownloads).not.toHaveBeenCalled();
  });
});
