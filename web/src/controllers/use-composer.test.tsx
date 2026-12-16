// Composer controller (B5): photo limits, the details form, Save Draft,
// publish gating, the upload gate's refusals and the post that lands.
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";

const uploadMedia = vi.fn();
const tagSuggestions = vi.fn();
const create = vi.fn();
const askForReview = vi.fn();
const push = vi.fn();
vi.mock("@/models/repositories/posts-repo", () => ({
  postsRepo: {
    uploadMedia: (...a: unknown[]) => uploadMedia(...a),
    tagSuggestions: (...a: unknown[]) => tagSuggestions(...a),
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
  // Publish stays off while a photo is still going up.
  await waitFor(() =>
    expect(
      Object.values(result.current.earlyUploads).every(
        (e) => e.state === "failed",
      ),
    ).toBe(true),
  );
}

beforeEach(() => {
  uploadMedia.mockReset();
  tagSuggestions.mockReset();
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
    expect(result.current.details.styleTags).toEqual(["adire"]);
    act(() => result.current.toggleTag("Adire"));
    expect(result.current.details.styleTags).toEqual([]);
  });

  it("publishes with a photo and a caption, a blank turnaround is 14 days, and what blocks is named", async () => {
    const { result } = setup();
    expect(result.current.canPublish).toBe(false);
    expect(result.current.blockers).toEqual([
      "Add at least one photo.",
      "Write a caption.",
    ]);
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    act(() => result.current.update({ caption: "Gown" }));
    expect(result.current.blockers).toEqual([
      "Wait for your photos to upload.",
    ]);
    await waitFor(() => expect(result.current.canPublish).toBe(true));
    expect(result.current.blockers).toEqual([]);
    act(() => result.current.update({ turnaround: "400" }));
    expect(result.current.canPublish).toBe(false);
    expect(result.current.blockers).toEqual([
      "Turnaround must be 1 to 365 days.",
    ]);
    act(() => result.current.update({ turnaround: "" }));
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m1" });
    create.mockResolvedValue({ id: "p1" });
    await act(async () => {
      await result.current.publish();
    });
    expect(create.mock.calls[0]![0].turnaround_days).toBe(14);
  });

  it("the garment length is optional, kept in range, and sent to the API when given", async () => {
    const { result } = setup();
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    act(() => result.current.update({ caption: "Gown" }));
    await waitFor(() => expect(result.current.canPublish).toBe(true));
    act(() => result.current.update({ garmentLength: "12" }));
    expect(result.current.blockers).toEqual([
      "Garment length must be 20 to 300 cm.",
    ]);
    act(() => result.current.update({ garmentLength: "142,46" }));
    expect(result.current.canPublish).toBe(true);
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m1" });
    create.mockResolvedValue({ id: "p1" });
    await act(async () => {
      await result.current.publish();
    });
    expect(create.mock.calls[0]![0].garment_length_cm).toBe(142.5);
    act(() => result.current.update({ garmentLength: "" }));
    await act(async () => {
      await result.current.publish();
    });
    expect(create.mock.calls[1]![0]).not.toHaveProperty("garment_length_cm");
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
    act(() => result.current.update({ price: "85,000", styleTags: ["adire"] }));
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
    expect(push).toHaveBeenCalledWith("/p/post-new");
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
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    act(() => result.current.update({ caption: "First drop" }));
    const [photo] = result.current.photos;
    await waitFor(() =>
      expect(result.current.earlyUploads[photo!.localId]).toEqual({
        state: "starting",
      }),
    );
    expect(result.current.canPublish).toBe(false);
    await act(async () => release({ id: "m1", url: "/u" }));
    await waitFor(() => expect(result.current.canPublish).toBe(true));
    await act(() => result.current.publish());
    expect(uploadMedia).toHaveBeenCalledTimes(1);
    expect(create).toHaveBeenCalled();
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

  it("a photo that fails to go up says why, holds Publish, and Retry sends it again", async () => {
    uploadMedia.mockRejectedValue(
      new ApiError("service_unavailable", "x", 503, {
        reason: "queue_unavailable",
      }),
    );
    const { result } = setup();
    await ready(result);
    const [photo] = result.current.photos;
    expect(result.current.earlyUploads[photo!.localId]).toEqual({
      state: "failed",
      message:
        "Uploads are briefly unavailable, so nothing was stored. Try again in a minute.",
    });
    expect(result.current.blockers).toEqual([
      "A photo didn’t upload. Retry it to publish.",
    ]);
    expect(result.current.canPublish).toBe(false);
    uploadMedia.mockResolvedValue({ id: "m1", url: "/u" });
    act(() => result.current.retryUpload(photo!.localId));
    await waitFor(() => expect(result.current.canPublish).toBe(true));
    expect(result.current.photos[0]!.uploaded).toEqual({ id: "m1", url: "/u" });
  });

  it("a failed publish keeps the form and says so", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/u" });
    create.mockRejectedValue(new ApiError("unknown_error", "x", 400));
    const { result } = setup();
    await ready(result);
    await act(() => result.current.publish());
    expect(result.current.phase).toBe("failed");
    expect(result.current.failure).toMatch(/Couldn’t publish/);
    expect(result.current.details.caption).toBe("First drop");
    expect(push).not.toHaveBeenCalled();
  });

  it("cancel drops a publish that is still going", async () => {
    uploadMedia.mockResolvedValue({ id: "m", url: "/u" });
    let finish: (v: { id: string }) => void = () => undefined;
    create.mockReturnValue(new Promise((resolve) => (finish = resolve)));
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
      finish({ id: "p" });
      await pending;
    });
    expect(push).not.toHaveBeenCalled();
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

describe("useComposer tag suggestions", () => {
  const suggestion = {
    audience: "women",
    tags: ["gown", "wedding"],
    vocabulary: {
      audience: ["women", "men", "unisex"],
      garment: ["gown", "dress"],
      occasion: ["wedding"],
      fabric: ["lace"],
    },
  };

  it("uploads the first photos, asks for tags and fills the audience and tags", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m/m1" });
    tagSuggestions.mockResolvedValue(suggestion);
    const { result } = setup();
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    act(() => result.current.update({ caption: "Lace gown" }));
    expect(result.current.suggestion.loading).toBe(true);
    await waitFor(() => expect(result.current.details.audience).toBe("women"));
    expect(tagSuggestions).toHaveBeenCalledWith(
      ["m1"],
      "Lace gown",
      expect.any(AbortSignal),
    );
    expect(result.current.details.styleTags).toEqual(["gown", "wedding"]);
    expect(result.current.suggestion.loading).toBe(false);
    expect(result.current.suggestion.vocabulary.fabric).toEqual(["lace"]);
    expect(result.current.photos[0]!.uploaded).toEqual({
      id: "m1",
      url: "/m/m1",
    });
  });

  it("the poster removes a tag, adds one and changes the audience, and a later answer never overrides it", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m/m1" });
    tagSuggestions.mockResolvedValue(suggestion);
    const { result } = setup();
    act(() => result.current.addFiles([imageFile("a.jpg")]));
    await waitFor(() => expect(result.current.details.audience).toBe("women"));
    act(() => result.current.toggleTag("wedding"));
    act(() => result.current.toggleTag("Lace"));
    act(() => result.current.setAudience("unisex"));
    expect(result.current.details.styleTags).toEqual(["gown", "lace"]);
    expect(result.current.details.audience).toBe("unisex");
    // A new photo and a new first photo each ask again; the poster's own choices stand.
    uploadMedia.mockResolvedValue({ id: "m2", url: "/m/m2" });
    tagSuggestions.mockResolvedValue({
      ...suggestion,
      audience: "men",
      tags: ["dress"],
    });
    act(() => result.current.addFiles([imageFile("b.jpg")]));
    act(() => result.current.movePhoto(1, 0));
    await waitFor(() => expect(tagSuggestions).toHaveBeenCalledTimes(3));
    await waitFor(() => expect(result.current.suggestion.loading).toBe(false));
    expect(result.current.details.audience).toBe("unisex");
    expect(result.current.details.styleTags).toEqual(["gown", "lace"]);
  });

  it("Publish sends the audience first, then the tags, and reuses the picture sent early", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m/m1" });
    tagSuggestions.mockResolvedValue(suggestion);
    create.mockResolvedValue({ id: "post-new" });
    const { result } = setup();
    await ready(result);
    await waitFor(() => expect(result.current.details.audience).toBe("women"));
    await act(() => result.current.publish());
    expect(create.mock.calls[0]![0].style_tags).toEqual([
      "women",
      "gown",
      "wedding",
    ]);
    expect(uploadMedia).toHaveBeenCalledTimes(1);
    expect(create.mock.calls[0]![0].media[0]).toEqual(
      expect.objectContaining({ media_id: "m1" }),
    );
  });

  it("Publish stays off while a picture is still going up, then never sends it twice", async () => {
    let finish: (v: { id: string; url: string }) => void = () => undefined;
    uploadMedia.mockReturnValue(new Promise((resolve) => (finish = resolve)));
    tagSuggestions.mockResolvedValue(suggestion);
    create.mockResolvedValue({ id: "post-new" });
    const { result } = setup();
    act(() => result.current.addFiles([imageFile("look.jpg")]));
    act(() => result.current.update({ caption: "First drop" }));
    expect(result.current.canPublish).toBe(false);
    await act(async () => finish({ id: "m1", url: "/m/m1" }));
    await waitFor(() => expect(result.current.canPublish).toBe(true));
    await act(() => result.current.publish());
    expect(uploadMedia).toHaveBeenCalledTimes(1);
    expect(create.mock.calls[0]![0].media[0]).toEqual(
      expect.objectContaining({ media_id: "m1" }),
    );
  });

  it("a suggestion that fails leaves no audience and no tags, and Publish still works", async () => {
    uploadMedia.mockResolvedValue({ id: "m1", url: "/m/m1" });
    tagSuggestions.mockRejectedValue(new ApiError("rate_limited", "slow", 429));
    create.mockResolvedValue({ id: "post-new" });
    const { result } = setup();
    await ready(result);
    await waitFor(() => expect(result.current.suggestion.loading).toBe(false));
    expect(result.current.details.audience).toBeNull();
    expect(result.current.details.styleTags).toEqual([]);
    expect(result.current.failure).toBeNull();
    await act(() => result.current.publish());
    expect(create.mock.calls[0]![0].style_tags).toEqual([]);
    expect(push).toHaveBeenCalledWith("/p/post-new");
  });

  it("a picture the gate refuses early is met again at Publish, where the refusal shows", async () => {
    uploadMedia.mockRejectedValue(
      new ApiError("refused_unsure", "Not sure.", 422, { appeal_token: "t" }),
    );
    const { result } = setup();
    await ready(result);
    await waitFor(() => expect(result.current.suggestion.loading).toBe(false));
    expect(tagSuggestions).not.toHaveBeenCalled();
    expect(result.current.photos[0]!.refusal).toBeNull();
    await act(() => result.current.publish());
    expect(result.current.phase).toBe("refused");
    expect(result.current.refused?.refusal?.message).toBe("Not sure.");
  });

  it("a saved draft that kept Women among its tags comes back as the audience", async () => {
    window.localStorage.setItem(
      "apparule.composer.draft.amara",
      JSON.stringify({
        caption: "Draft",
        styleTags: ["Women", "Aso Oke"],
        price: "",
        quote: false,
        turnaround: "7",
        fabricNotes: "",
      }),
    );
    const { result } = setup();
    await waitFor(() => expect(result.current.details.audience).toBe("women"));
    expect(result.current.details.styleTags).toEqual(["aso-oke"]);
  });
});
