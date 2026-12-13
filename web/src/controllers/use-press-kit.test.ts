import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const myKit = vi.fn();
const saveKit = vi.fn();
const saveEventKit = vi.fn();
const uploadPicture = vi.fn();
const eventAccreditations = vi.fn();
const addKitImage = vi.fn();
vi.mock("@/models/repositories/trade-repo", async (orig) => ({
  ...(await orig<object>()),
  pressRepo: {
    myKit: (...a: unknown[]) => myKit(...a),
    eventKit: (...a: unknown[]) => myKit(...a),
    saveKit: (...a: unknown[]) => saveKit(...a),
    saveEventKit: (...a: unknown[]) => saveEventKit(...a),
    uploadPicture: (...a: unknown[]) => uploadPicture(...a),
    addKitImage: (...a: unknown[]) => addKitImage(...a),
    eventAccreditations: (...a: unknown[]) => eventAccreditations(...a),
  },
}));

import { ApiError } from "@/lib/api";
import { useEventPress, usePressKit } from "./use-trade";

const draft = {
  bio: "Ankara",
  contact_name: "",
  contact_email: "",
  contact_phone: "",
  published: false,
};
const unsaved = {
  published: false,
  bio: "",
  contact: null,
  contact_held: false,
  images: [],
  can_edit: true,
};

beforeEach(() => {
  vi.clearAllMocks();
  myKit.mockResolvedValue(unsaved);
  uploadPicture.mockResolvedValue({ id: "m1", url: "/m1" });
  addKitImage.mockResolvedValue({ id: "img1" });
});

describe("usePressKit addImage", () => {
  it("saves a kit that was never saved, then adds the picture to it", async () => {
    saveEventKit.mockResolvedValue({ ...unsaved, id: "k-new" });
    const { result } = renderHook(() =>
      usePressKit({ kind: "event", id: "e1" }),
    );
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    let ok = false;
    await act(async () => {
      ok = await result.current.addImage(
        new File(["x"], "a.png"),
        "",
        "photo",
        draft,
      );
    });
    expect(ok).toBe(true);
    expect(saveEventKit).toHaveBeenCalledWith("e1", draft);
    expect(addKitImage).toHaveBeenCalledWith("k-new", "m1", "", "photo");
  });

  it("reports a failure when there is no kit and no form to save it from", async () => {
    const { result } = renderHook(() =>
      usePressKit({ kind: "event", id: "e1" }),
    );
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    let ok = true;
    await act(async () => {
      ok = await result.current.addImage(new File(["x"], "a.png"), "");
    });
    expect(ok).toBe(false);
    expect(addKitImage).not.toHaveBeenCalled();
  });
});

describe("useEventPress", () => {
  it("reads a 404 for a non-host as the page to ask for a pass", async () => {
    eventAccreditations.mockRejectedValue(new ApiError("not_found", "x", 404));
    const { result } = renderHook(() => useEventPress("e1"));
    await waitFor(() => expect(result.current.state.status).toBe("ready"));
    expect(result.current.isHost).toBe(false);
  });

  it("still fails on a server error", async () => {
    eventAccreditations.mockRejectedValue(new ApiError("boom", "x", 500));
    const { result } = renderHook(() => useEventPress("e2"));
    await waitFor(() => expect(result.current.state.status).toBe("error"));
  });
});
