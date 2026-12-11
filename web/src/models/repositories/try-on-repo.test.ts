import { afterEach, describe, expect, it, vi } from "vitest";
import {
  parseLook,
  parseRender,
  parseRenderAnswer,
  tryOnRepo,
} from "./try-on-repo";

afterEach(() => vi.restoreAllMocks());

describe("parseLook", () => {

  it("keeps the garment's fields and fills a missing base colour", () => {
    const look = parseLook({
      post_id: "p1",
      garment_3d: {
        status: "ready",
        kind: "sketch",
        glb_url: "/a.glb",
        preview_url: "/a.png",
        wearer: "woman",
        base_colour: "#112233",
      },
    });
    expect(look.garment_3d).toEqual({
      status: "ready",
      kind: "sketch",
      glb_url: "/a.glb",
      preview_url: "/a.png",
      wearer: "woman",
      base_colour: "#112233",
    });
  });
});

describe("parseRender", () => {
  it("reads a ready picture, a rendering one, and nothing otherwise", () => {
    expect(
      parseRender({
        status: "ready",
        image_url: "/a.jpg",
        person_kind: "photo",
      }),
    ).toEqual({ status: "ready", image_url: "/a.jpg", person_kind: "photo" });
    expect(parseRender({ status: "rendering" })).toEqual({
      status: "rendering",
      image_url: null,
      person_kind: null,
    });
    expect(parseRender(null)).toBeNull();
    expect(parseRender({ status: "ready" })).toBeNull();
    expect(parseRender({ status: "weird", image_url: "/a.jpg" })).toBeNull();
  });

  it("drops a person kind it does not know and the look reads render null by default", () => {
    expect(
      parseRender({ status: "ready", image_url: "/a.jpg", person_kind: "x" })
        ?.person_kind,
    ).toBeNull();
    expect(parseLook({ post_id: "p1" }).render).toBeNull();
    expect(
      parseLook({
        post_id: "p1",
        render: { status: "ready", image_url: "/a.jpg", person_kind: "body" },
      }).render,
    ).toMatchObject({ image_url: "/a.jpg", person_kind: "body" });
  });

  it("a render answer without a picture is still rendering", () => {
    expect(parseRenderAnswer({ status: "rendering" })).toEqual({
      status: "rendering",
    });
    expect(parseRenderAnswer({ status: "ready" })).toEqual({
      status: "rendering",
    });
    expect(
      parseRenderAnswer({
        status: "ready",
        image_url: "/a.jpg",
        person_kind: "body",
      }),
    ).toEqual({ status: "ready", image_url: "/a.jpg", person_kind: "body" });
  });
});

describe("tryOnRepo", () => {
  function fetchOnce(body: unknown, status = 200) {
    return vi.spyOn(globalThis, "fetch").mockResolvedValue(
      new Response(JSON.stringify(body), {
        status,
        headers: { "Content-Type": "application/json" },
      }),
    );
  }

  it("posts the render with only the chosen ids and reads a 200", async () => {
    const spy = fetchOnce(
      { status: "ready", image_url: "/a.jpg", person_kind: "photo" },
      200,
    );
    expect(
      await tryOnRepo.render("p1", { fabric_id: "satin", colour_id: null }),
    ).toEqual({ status: "ready", image_url: "/a.jpg", person_kind: "photo" });
    expect(String(spy.mock.calls[0]![0])).toMatch(
      /\/posts\/p1\/try-on\/render$/,
    );
    expect(spy.mock.calls[0]![1]).toMatchObject({ method: "POST" });
    expect(JSON.parse(String(spy.mock.calls[0]![1]!.body))).toEqual({
      fabric_id: "satin",
    });
  });

  it("reads a 202 render as rendering", async () => {
    fetchOnce({ status: "rendering" }, 202);
    expect(
      await tryOnRepo.render("p1", { fabric_id: null, colour_id: null }),
    ).toEqual({ status: "rendering" });
  });

  it("a refused render arrives as its typed error", async () => {
    fetchOnce(
      { error: { code: "consent_required", message: "OK first" } },
      409,
    );
    await expect(
      tryOnRepo.render("p1", { fabric_id: null, colour_id: null }),
    ).rejects.toMatchObject({ code: "consent_required", status: 409 });
    fetchOnce({ error: { code: "rate_limited", message: "Slow down" } }, 429);
    await expect(
      tryOnRepo.render("p1", { fabric_id: null, colour_id: null }),
    ).rejects.toMatchObject({ status: 429 });
  });

});
