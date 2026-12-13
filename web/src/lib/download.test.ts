import { afterEach, describe, expect, it, vi } from "vitest";
import { saveBlob, startDownload } from "./download";

afterEach(() => {
  vi.restoreAllMocks();
  vi.useRealTimers();
});

describe("startDownload", () => {
  it("clicks an anchor that carries the address and the file name, then removes it", () => {
    const click = vi
      .spyOn(HTMLAnchorElement.prototype, "click")
      .mockImplementation(function (this: HTMLAnchorElement) {
        expect(this.getAttribute("href")).toBe("https://files.example/a.jpg");
        expect(this.download).toBe("photo-01.jpg");
        expect(document.body.contains(this)).toBe(true);
      });
    startDownload("https://files.example/a.jpg", "photo-01.jpg");
    expect(click).toHaveBeenCalledTimes(1);
    expect(document.querySelector("a[download]")).toBeNull();
  });
});

describe("saveBlob", () => {
  it("downloads the bytes under the name and frees the address after", () => {
    vi.useFakeTimers();
    const create = vi.fn(() => "blob:x");
    const revoke = vi.fn();
    Object.assign(URL, { createObjectURL: create, revokeObjectURL: revoke });
    const click = vi
      .spyOn(HTMLAnchorElement.prototype, "click")
      .mockImplementation(function (this: HTMLAnchorElement) {
        expect(this.getAttribute("href")).toBe("blob:x");
        expect(this.download).toBe("line-sheet.csv");
      });
    saveBlob(new Blob(["a,b"]), "line-sheet.csv");
    expect(click).toHaveBeenCalledTimes(1);
    expect(revoke).not.toHaveBeenCalled();
    vi.advanceTimersByTime(1000);
    expect(revoke).toHaveBeenCalledWith("blob:x");
  });
});
