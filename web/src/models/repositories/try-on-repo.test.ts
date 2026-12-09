import { afterEach, describe, expect, it, vi } from "vitest";
import { parseLook, tryOnRepo } from "./try-on-repo";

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
});
