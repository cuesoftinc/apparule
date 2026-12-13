// GET /api/mock/v1/explore?category: the chips answer with the server's
// rules over the seeded posts (R120).
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { GET } from "./route";

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});

afterEach(() => {
  vi.unstubAllEnvs();
});

async function explore(query = "") {
  const res = await GET(
    new Request(`http://test/api/mock/v1/explore?${query.replace(/^&/, "")}`),
  );
  const body = await res.json();
  return {
    status: res.status,
    body,
    ids: (body.items ?? []).map((p: { id: string }) => p.id) as string[],
  };
}

describe("GET /api/mock/v1/explore?category", () => {
  it("Men returns the men posts, with unisex, and no women post", async () => {
    const { ids, body } = await explore("&category=men");
    expect(ids).toEqual(
      expect.arrayContaining([
        "post-agbada",
        "post-print-brothers",
        "post-asooke-set",
        "post-print-couple",
      ]),
    );
    for (const woman of [
      "post-bridal-gown",
      "post-ankara-gown",
      "post-evening-gown",
      "post-runway-orange",
    ]) {
      expect(ids).not.toContain(woman);
    }
    for (const post of body.items) {
      expect(
        post.style_tags.some((t: string) => t === "men" || t === "unisex"),
      ).toBe(true);
    }
  });

  it("Women returns the women posts and unisex, and no men post", async () => {
    const { ids } = await explore("&category=women");
    expect(ids).toEqual(
      expect.arrayContaining(["post-bridal-gown", "post-ankara-gown"]),
    );
    expect(ids).toContain("post-print-couple");
    expect(ids).not.toContain("post-agbada");
    expect(ids).not.toContain("post-print-brothers");
  });

  it("Ankara and Aso Oke answer their tagged posts", async () => {
    const ankara = await explore("&category=ankara");
    expect(ankara.ids.sort()).toEqual(["post-ankara-gown", "post-fabric-drop"]);
    const aso = await explore("&category=aso_oke");
    expect(aso.ids).toEqual(["post-asooke-set"]);
  });

  it("no category answers every post, and an unknown one is 422", async () => {
    const all = await explore();
    const men = await explore("&category=men");
    const women = await explore("&category=women");
    expect(all.ids.length).toBeGreaterThan(men.ids.length);
    expect(all.ids.length).toBeGreaterThan(women.ids.length);
    const bad = await explore("&category=kids");
    expect(bad.status).toBe(422);
    expect(bad.body.error.code).toBe("validation_failed");
  });

  it("a cursor made under one category never leaks its posts into another", async () => {
    const first = await explore("category=women&limit=1");
    expect(first.body.next_cursor).not.toBeNull();
    const other = await explore(
      `category=men&limit=1&cursor=${first.body.next_cursor}`,
    );
    expect(other.status).toBe(200);
    expect(other.body.items).toHaveLength(1);
    const tags: string[] = other.body.items[0].style_tags;
    expect(tags.some((t) => t === "men" || t === "unisex")).toBe(true);
  });
});
