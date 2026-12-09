import { describe, expect, it } from "vitest";
import { parseLook } from "@/models/repositories/try-on-repo";
import { stateForLook } from "./try-on-state";

const garment = (status: string | null) =>
  parseLook({
    post_id: "p",
    garment_3d: status
      ? ({
          status,
          kind: "post",
          glb_url: "/g.glb",
          preview_url: null,
          wearer: null,
          base_colour: "#aabbcc",
        } as never)
      : null,
  });

describe("stateForLook", () => {
  it("no garment: nothing to try on", () => {
    expect(stateForLook(garment(null))).toEqual({
      kind: "unavailable",
      reason: "none",
    });
  });
  it("queued and processing wait", () => {
    expect(stateForLook(garment("queued")).kind).toBe("garment_pending");
    expect(stateForLook(garment("processing")).kind).toBe("garment_pending");
  });
  it("failed is unavailable with its own reason", () => {
    expect(stateForLook(garment("failed"))).toEqual({
      kind: "unavailable",
      reason: "failed",
    });
  });
  it("ready goes on to the fit", () => {
    expect(stateForLook(garment("ready")).kind).toBe("fitting");
  });
});
