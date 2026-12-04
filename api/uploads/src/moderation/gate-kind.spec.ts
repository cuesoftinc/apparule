import { gateKindFor } from "./gate-kind";

describe("gateKindFor", () => {
  it("routes post media and attachments, and skips the measurement photos", () => {
    expect(gateKindFor("post_media")).toBe("post");
    expect(gateKindFor("attachment")).toBe("attachment");
    expect(gateKindFor("capture")).toBeNull();
  });
});
