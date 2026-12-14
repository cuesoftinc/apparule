import { afterEach, describe, expect, it, vi } from "vitest";
import { portraitRepo } from "./portrait-repo";

afterEach(() => vi.restoreAllMocks());

function fetchOnce(body: unknown, status = 200) {
  return vi.spyOn(globalThis, "fetch").mockResolvedValue(
    new Response(body === null ? "null" : JSON.stringify(body), {
      status,
      headers: { "Content-Type": "application/json" },
    }),
  );
}

describe("portraitRepo", () => {
  it("posts the render and reads 200 and 202", async () => {
    const spy = fetchOnce(
      { status: "ready", image_url: "/p.jpg", person_kind: "photo" },
      200,
    );
    expect(await portraitRepo.render()).toEqual({
      status: "ready",
      image_url: "/p.jpg",
      person_kind: "photo",
    });
    expect(spy.mock.calls[0]![1]).toMatchObject({
      method: "POST",
      // The web asks which body to show, so the API may answer that it must.
      headers: { "X-Apparule-Handles": "body_choice_required" },
    });
    fetchOnce({ status: "rendering" }, 202);
    expect(await portraitRepo.render()).toEqual({ status: "rendering" });
  });

  it("a refusal arrives as its typed error", async () => {
    fetchOnce({ error: { code: "no_person", message: "No photo" } }, 409);
    await expect(portraitRepo.render()).rejects.toMatchObject({
      code: "no_person",
      status: 409,
    });
  });
});
