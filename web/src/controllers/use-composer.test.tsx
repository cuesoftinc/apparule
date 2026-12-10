// Composer controller (B5): photo limits, the details form, Save Draft,
// publish gating, the upload gate's refusals and the post that lands.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const uploadMedia = vi.fn();
const create = vi.fn();
const askForReview = vi.fn();
const push = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    uploadMedia: (...a: unknown[]) => uploadMedia(...a),
    create: (...a: unknown[]) => create(...a),
    askForReview: (...a: unknown[]) => askForReview(...a),
  },
  GATE_REFUSALS: ["refused_not_fashion", "refused_unsure", "refused_unsafe"],
}));
vi.mock("next/navigation", () => ({
  useRouter: () => ({ push }),
}));

import { ApiError } from "@/lib/api";
import { useComposer } from "./use-composer";
import { hasUnsavedWork, saveUnsavedWork } from "@/lib/unsaved-work";

function imageFile(name: string, type = "image/jpeg", size = 1024): File {
  return new File([new ArrayBuffer(size)], name, { type });
}

const onPublished = vi.fn();
const setup = (currency: string | null = "NGN") =>
  renderHook(() =>
    useComposer({
      username: "amara",
      designerName: "Amara",
      currency,
      onPublished,
    }),
  );

async function ready(result: ReturnType<typeof setup>["result"]) {
  act(() => result.current.addFiles([imageFile("look.jpg")]));
  act(() => result.current.update({ caption: "First drop", turnaround: "14" }));
}

beforeEach(() => {
  uploadMedia.mockReset();
  create.mockReset();
  askForReview.mockReset();
  push.mockReset();
  onPublished.mockReset();
  window.localStorage.clear();
  vi.stubGlobal(
    "URL",
    Object.assign(URL, { createObjectURL: () => "blob:mock" }),
  );
});

describe("useComposer and a session that ends", () => {
  it("holds unsaved work while photos are added, and keeps the draft on request", () => {
    const { result, unmount } = setup();
    expect(hasUnsavedWork()).toBe(false);
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    act(() => result.current.update({ caption: "First drop" }));
    expect(hasUnsavedWork()).toBe(true);
    saveUnsavedWork();
    expect(
      JSON.parse(
        window.localStorage.getItem("apparule.composer.draft.amara") ?? "{}",
      ).caption,
    ).toBe("First drop");
    unmount();
    expect(hasUnsavedWork()).toBe(false);
  });

  it("holds none once the photos are removed", () => {
    const { result } = setup();
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    const [photo] = result.current.photos;
    act(() => result.current.removePhoto(photo.localId));
    expect(hasUnsavedWork()).toBe(false);
  });
});

describe("useComposer", () => {
  it("rejects wrong types and caps at 10 photos", () => {
    const { result } = setup();
    act(() => result.current.addFiles([imageFile("a.gif", "image/gif")]));
    expect(result.current.photos).toHaveLength(0);
    expect(result.current.dropError).toMatch(/JPEG, PNG, or WebP/);

    act(() =>
      result.current.addFiles(
        Array.from({ length: 11 }, (_, i) => imageFile(`f${i}.jpg`)),
      ),
    );
    expect(result.current.photos).toHaveLength(10);
    expect(result.current.dropError).toMatch(/at most 10/);
  });

  it("rejects a photo over 10 MB", () => {
    const { result } = setup();
    act(() =>
      result.current.addFiles([
        imageFile("big.jpg", "image/jpeg", 11 * 1024 * 1024),
      ]),
    );
    expect(result.current.photos).toHaveLength(0);
    expect(result.current.dropError).toMatch(/10 MB/);
  });

  it("moves and removes photos", () => {
    const { result } = setup();
    act(() =>
      result.current.addFiles([imageFile("a.jpg"), imageFile("b.jpg")]),
    );
    const [a, b] = result.current.photos;
    act(() => result.current.movePhoto(0, 1));
    expect(result.current.photos.map((p) => p.localId)).toEqual([
      b!.localId,
      a!.localId,
    ]);
    act(() => result.current.removePhoto(a!.localId));
    expect(result.current.photos).toHaveLength(1);
  });

  it("starts with the Outfit by alt text and toggles style tags", () => {
    const { result } = setup();
    expect(result.current.details.altText).toBe("Outfit by Amara");
    act(() => result.current.toggleTag("Adire"));
    expect(result.current.details.styleTags).toEqual(["Adire"]);
    act(() => result.current.toggleTag("Adire"));
    expect(result.current.details.styleTags).toEqual([]);
  });

  it("publishes only with a photo, a caption and a turnaround", () => {
    const { result } = setup();
    expect(result.current.canPublish).toBe(false);
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    expect(result.current.canPublish).toBe(false);
    act(() => result.current.update({ caption: "Gown" }));
    expect(result.current.canPublish).toBe(false);
    act(() => result.current.update({ turnaround: "14" }));
    expect(result.current.canPublish).toBe(true);
  });

  it("Save Draft keeps the details and a reload brings them back", async () => {
    const { result: firstResult, unmount } = setup();
    act(() => firstResult.current.update({ caption: "Draft caption" }));
    let saved = false;
    act(() => {
      saved = firstResult.current.saveDraft();
    });
    expect(saved).toBe(true);
    unmount();
    const { result: againResult } = setup();
    await waitFor(() =>
      expect(againResult.current.details.caption).toBe("Draft caption"),
    );
  });

  it("publishes with uploaded urls, price in minor units and the default alt", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/api/mock/v1/media/m1" });
    create.mockResolvedValue({ id: "post-new" });
    const { result } = setup();
    await ready(result);
    act(() => result.current.update({ price: "85,000", styleTags: ["Adire"] }));
    await act(() => result.current.publish());
    expect(create).toHaveBeenCalledWith(
      expect.objectContaining({
        caption: "First drop",
        style_tags: ["adire"],
        base_price_cents: 8_500_000,
        price: { amount_minor: 8_500_000, currency: "NGN" },
        turnaround_days: 14,
        media: [
          expect.objectContaining({
            url: "/api/mock/v1/media/m1",
            alt_text: "Outfit by Amara",
          }),
        ],
      }),
    );
    expect(onPublished).toHaveBeenCalled();
    expect(push).toHaveBeenCalledWith("/dashboard");
  });

  it("says the safety check is starting while a photo waits for it", async () => {
    let release: (v: { id: string; url: string }) => void = () => undefined;
    uploadMedia.mockImplementation(
      (_file: File, options: { onSafetyCheckStarting?: () => void }) => {
        options.onSafetyCheckStarting?.();
        return new Promise((resolve) => (release = resolve));
      },
    );
    create.mockResolvedValue({ id: "p" });
    const { result } = setup();
    await ready(result);
    let publishing!: Promise<unknown>;
    act(() => {
      publishing = result.current.publish();
    });
    await waitFor(() => expect(result.current.safetyStarting).toBe(true));
    await act(async () => {
      release({ id: "m1", url: "/u" });
      await publishing;
    });
    expect(result.current.safetyStarting).toBe(false);
  });

  it("prices a look in the designer's own currency, never an assumed one", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/u" });
    create.mockResolvedValue({ id: "p" });
    const { result } = setup("JPY");
    await ready(result);
    act(() => result.current.update({ price: "8,000" }));
    await act(() => result.current.publish());
    expect(create).toHaveBeenLastCalledWith(
      expect.objectContaining({
        base_price_cents: 8_000,
        price: { amount_minor: 8_000, currency: "JPY" },
      }),
    );
  });

  it("with no currency of the designer's own, the look is quoted on request", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/u" });
    create.mockResolvedValue({ id: "p" });
    const { result } = setup(null);
    await ready(result);
    act(() => result.current.update({ price: "85,000" }));
    await act(() => result.current.publish());
    expect(create).toHaveBeenLastCalledWith(
      expect.objectContaining({ base_price_cents: null, price: null }),
    );
  });

  it("Quote on Request sends no price", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/u" });
    create.mockResolvedValue({ id: "p" });
    const { result } = setup();
    await ready(result);
    act(() => result.current.update({ quote: true, price: "5" }));
    await act(() => result.current.publish());
    expect(create).toHaveBeenCalledWith(
      expect.objectContaining({ base_price_cents: null, price: null }),
    );
  });

  it("a failed upload keeps the form and says so", async () => {
    uploadMedia.mockRejectedValue(new ApiError("upload_failed", "x", 503));
    const { result } = setup();
    await ready(result);
    await act(() => result.current.publish());
    expect(result.current.phase).toBe("failed");
    expect(result.current.failure).toMatch(/Couldn’t publish/);
    expect(result.current.details.caption).toBe("First drop");
    expect(push).not.toHaveBeenCalled();
  });

  it("cancel drops a publish that is still going", async () => {
    let finish: (v: { id: string; url: string }) => void = () => undefined;
    uploadMedia.mockReturnValue(new Promise((resolve) => (finish = resolve)));
    const { result } = setup();
    await ready(result);
    let pending: Promise<unknown> = Promise.resolve();
    act(() => {
      pending = result.current.publish();
    });
    expect(result.current.phase).toBe("uploading");
    act(() => result.current.cancelPublish());
    expect(result.current.phase).toBe("idle");
    await act(async () => {
      finish({ id: "m", url: "/u" });
      await pending;
    });
    expect(create).not.toHaveBeenCalled();
  });

  describe("upload gate refusals", () => {
    const refuse = (code: string, details?: Record<string, unknown>) =>
      uploadMedia.mockRejectedValue(
        new ApiError(code, `Plain words for ${code}`, 422, details),
      );

    it("a clear refusal opens Not Accepted with no review", async () => {
      refuse("refused_not_fashion");
      const { result } = setup();
      await ready(result);
      await act(() => result.current.publish());
      expect(result.current.phase).toBe("refused");
      expect(result.current.refused?.refusal).toEqual({
        message: "Plain words for refused_not_fashion",
        appealToken: null,
        review: "idle",
      });
      await act(() =>
        result.current.askForReview(result.current.refused!.localId),
      );
      expect(askForReview).not.toHaveBeenCalled();
    });

    it("an unsure photo can be sent for review with its token", async () => {
      refuse("refused_unsure", { appeal_token: "tok-1" });
      askForReview.mockResolvedValue({ status: "in_review" });
      const { result } = setup();
      await ready(result);
      await act(() => result.current.publish());
      await act(() =>
        result.current.askForReview(result.current.refused!.localId),
      );
      expect(askForReview).toHaveBeenCalledWith("tok-1");
      expect(result.current.refused?.refusal?.review).toBe("sent");
    });

    it("a failed review request can be tried again", async () => {
      refuse("refused_unsure", { appeal_token: "tok-2" });
      askForReview.mockRejectedValue(new Error("offline"));
      const { result } = setup();
      await ready(result);
      await act(() => result.current.publish());
      await act(() =>
        result.current.askForReview(result.current.refused!.localId),
      );
      expect(result.current.refused?.refusal?.review).toBe("failed");
    });
  });
});
