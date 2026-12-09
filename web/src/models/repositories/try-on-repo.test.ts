import { afterEach, describe, expect, it, vi } from "vitest";
import {
  parseLook,
  parseRender,
  parseRenderAnswer,
  tryOnRepo,
} from "./try-on-repo";

afterEach(() => vi.restoreAllMocks());

describe("parseLook", () => {
  it("defaults empty lists and a null garment", () => {
    const look = parseLook({ post_id: "p1" });
    expect(look).toMatchObject({
      fabrics: [],
      colours: [],
      garment_3d: null,
      price: null,
      choice: null,
    });
  });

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

  it("reads the look from the post's try-on path", async () => {
    const spy = fetchOnce({ post_id: "p1", title: "Gown" });
    const look = await tryOnRepo.look("p1");
    expect(String(spy.mock.calls[0]![0])).toMatch(/\/v1\/posts\/p1\/try-on$/);
    expect(look.title).toBe("Gown");
  });

  it("posts the fit and reads a 202", async () => {
    const spy = fetchOnce({ status: "processing" }, 202);
    expect(await tryOnRepo.fit("p1")).toEqual({ status: "processing" });
    expect(String(spy.mock.calls[0]![0])).toMatch(/\/try-on\/fit$/);
    expect(spy.mock.calls[0]![1]).toMatchObject({ method: "POST" });
  });

  it("attaches a sketch with its id", async () => {
    const spy = fetchOnce({});
    await tryOnRepo.attachSketch("p1", "sk1");
    expect(String(spy.mock.calls[0]![0])).toMatch(/\/posts\/p1\/garment-3d$/);
    expect(spy.mock.calls[0]![1]!.body).toBe(
      JSON.stringify({ sketch_id: "sk1" }),
    );
  });

  it("creates a sketch with image_key, title and wearer_hint", async () => {
    const spy = fetchOnce({ id: "s" }, 201);
    await tryOnRepo.createSketch({
      image_key: "k",
      title: "T",
      wearer_hint: "woman",
    });
    expect(String(spy.mock.calls[0]![0])).toMatch(
      /designer\/garment-sketches$/,
    );
    expect(JSON.parse(String(spy.mock.calls[0]![1]!.body))).toEqual({
      image_key: "k",
      title: "T",
      wearer_hint: "woman",
    });
  });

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

  it("deletes the pictures of a look with DELETE", async () => {
    const spy = vi
      .spyOn(globalThis, "fetch")
      .mockResolvedValue(new Response(null, { status: 204 }));
    await tryOnRepo.deleteRender("p1");
    expect(String(spy.mock.calls[0]![0])).toMatch(
      /\/posts\/p1\/try-on\/render$/,
    );
    expect(spy.mock.calls[0]![1]).toMatchObject({ method: "DELETE" });
  });

  it("saves the photo consent and reads it back", async () => {
    const spy = fetchOnce({ try_on_photo_consent: true });
    expect(await tryOnRepo.setConsent(true)).toEqual({
      try_on_photo_consent: true,
    });
    expect(String(spy.mock.calls[0]![0])).toMatch(/\/me\/try-on-consent$/);
    expect(spy.mock.calls[0]![1]).toMatchObject({ method: "PUT" });
    expect(JSON.parse(String(spy.mock.calls[0]![1]!.body))).toEqual({
      try_on_photo_consent: true,
    });
  });
});
