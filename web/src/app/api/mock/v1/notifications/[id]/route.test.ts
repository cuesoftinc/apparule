// DELETE /notifications/{id} in the mock: the caller's own row leaves the list
// and stays gone, a repeat is a 204, and another account's row is never touched.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { resetStore } from "@/mocks/store";
import { GET } from "../route";
import { DELETE } from "./route";

const at = (id: string) => ({ params: Promise.resolve({ id }) });
const as = (actor: string) => ({ headers: { "x-mock-actor": actor } });

async function listed(actor: string): Promise<string[]> {
  const res = await GET(
    new Request("http://test/api/mock/v1/notifications", as(actor)),
  );
  return ((await res.json()) as { items: { id: string }[] }).items.map(
    (n) => n.id,
  );
}

beforeEach(() => {
  vi.stubEnv("NEXT_PUBLIC_TEST_MODE", "true");
  resetStore();
});

afterEach(() => {
  vi.unstubAllEnvs();
});

describe("DELETE /api/mock/v1/notifications/{id}", () => {
  it("dismisses one row, repeats as 204, and never touches another account's row", async () => {
    const mine = await listed("kiki.adeyemi");
    expect(mine.length).toBeGreaterThan(1);
    const [gone, ...kept] = mine;
    const url = `http://test/api/mock/v1/notifications/${gone}`;

    const stranger = await DELETE(
      new Request(url, { method: "DELETE", ...as("tunde.o") }),
      at(gone!),
    );
    expect(stranger.status).toBe(204);
    expect(await listed("kiki.adeyemi")).toEqual(mine);

    const own = await DELETE(
      new Request(url, { method: "DELETE", ...as("kiki.adeyemi") }),
      at(gone!),
    );
    expect(own.status).toBe(204);
    expect(await listed("kiki.adeyemi")).toEqual(kept);

    const again = await DELETE(
      new Request(url, { method: "DELETE", ...as("kiki.adeyemi") }),
      at(gone!),
    );
    expect(again.status).toBe(204);
    expect(await listed("kiki.adeyemi")).toEqual(kept);
  });
});
