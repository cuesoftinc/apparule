// Become a Designer controller (B8, C13).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { ApiError } from "@/lib/api";

const enable = vi.fn();
vi.mock("@/models/repositories/designer-repo", () => ({
  designerRepo: { enable: (...a: unknown[]) => enable(...a) },
}));

import { bioFor, useDesignerApplication } from "./use-designer-application";

beforeEach(() => {
  enable.mockReset();
});

describe("bioFor", () => {
  it("joins location and link, dropping empty parts", () => {
    expect(
      bioFor({ brandName: "A", location: " Abuja, Nigeria ", link: "@a" }),
    ).toBe("Abuja, Nigeria · @a");
    expect(bioFor({ brandName: "A", location: "", link: "@a" })).toBe("@a");
    expect(bioFor({ brandName: "A", location: "", link: "" })).toBe("");
  });
});

describe("useDesignerApplication", () => {
  it("enables the profile with the brand name and bio, then reports sent", async () => {
    enable.mockResolvedValue({ id: "des-1" });
    const onEnabled = vi.fn();
    const { result } = renderHook(() => useDesignerApplication(onEnabled));
    await act(() =>
      result.current.submit({
        brandName: " Atelier Zainab ",
        location: "Abuja, Nigeria",
        link: "@atelierzainab",
      }),
    );
    expect(enable).toHaveBeenCalledWith(
      "Atelier Zainab",
      "Abuja, Nigeria · @atelierzainab",
    );
    expect(onEnabled).toHaveBeenCalledTimes(1);
    expect(result.current.phase).toBe("submitted");
  });

  it("asks for a brand name before sending anything", async () => {
    const { result } = renderHook(() => useDesignerApplication());
    await act(() =>
      result.current.submit({ brandName: "  ", location: "", link: "" }),
    );
    expect(enable).not.toHaveBeenCalled();
    expect(result.current.fieldError).toBe("Brand name is required");
    expect(result.current.phase).toBe("idle");
  });

  it("lands in error on a failure and can try again", async () => {
    enable.mockRejectedValueOnce(new Error("offline"));
    enable.mockResolvedValueOnce({ id: "des-1" });
    const { result } = renderHook(() => useDesignerApplication());
    const input = { brandName: "A", location: "", link: "" };
    await act(() => result.current.submit(input));
    expect(result.current.phase).toBe("error");
    await act(() => result.current.submit(input));
    expect(result.current.phase).toBe("submitted");
  });

  it("reads an existing profile (409) as sent", async () => {
    enable.mockImplementation(async () => {
      throw new ApiError("conflict", "exists", 409);
    });
    const { result } = renderHook(() => useDesignerApplication());
    await act(() =>
      result.current.submit({ brandName: "A", location: "", link: "" }),
    );
    expect(result.current.phase).toBe("submitted");
  });
});
