import { describe, expect, it } from "vitest";
import { lookName } from "./look-name";

describe("lookName", () => {
  it("keeps a designer's title", () => {
    expect(lookName("Ankara Maxi Skirt")).toBe("Ankara Maxi Skirt");
  });

  it("takes a caption's first sentence or clause", () => {
    expect(lookName("Aso-ebi season in Houston. Swiss lace in teal.")).toBe(
      "Aso-ebi season in Houston",
    );
    expect(
      lookName("Matching print set for two — coordination, no costume"),
    ).toBe("Matching print set for two");
    expect(
      lookName(
        "藍染めの羽織、裏地は西陣の古い帯から。着物の袖を再解釈しました。",
      ),
    ).toBe("藍染めの羽織、裏地は西陣の古い帯から");
  });

  it("cuts a long name with an ellipsis", () => {
    const long = "word ".repeat(30);
    const name = lookName(long);
    expect([...name]).toHaveLength(60);
    expect(name.endsWith("…")).toBe(true);
  });

  it("cuts a long caption without a full stop at its first comma", () => {
    expect(
      lookName(
        "Aso-ebi for a London-Lagos wedding, 8 bridesmaids across 4 fabrics",
      ),
    ).toBe("Aso-ebi for a London-Lagos wedding");
    expect(lookName("Red, bold")).toBe("Red, bold");
  });
});
