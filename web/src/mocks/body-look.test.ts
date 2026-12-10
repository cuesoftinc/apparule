import { beforeEach, describe, expect, it } from "vitest";
import { bodyLookOf, clearBodyLooks, saveBodyLook } from "./body-look";

beforeEach(() => clearBodyLooks());

describe("mock body look", () => {
  it("defaults the hair from the sex and asks for the tone", () => {
    expect(bodyLookOf("a", "women")).toEqual({
      hair: "bob",
      hair_colour: "black",
      skin_tone: "medium",
      skin_tone_chosen: false,
    });
    expect(bodyLookOf("a", "men").hair).toBe("low_cut");
    expect(bodyLookOf("a", "neutral").hair).toBe("crop");
  });

  it("keeps the choices, and a colour must suit the style", () => {
    saveBodyLook("a", {
      hair: "hijab",
      hair_colour: "auburn",
      skin_tone: "ebony",
    });
    expect(bodyLookOf("a", "women")).toMatchObject({
      hair: "hijab",
      hair_colour: "ivory",
      skin_tone: "ebony",
      skin_tone_chosen: true,
    });
    saveBodyLook("a", { hair_colour: "navy" });
    expect(bodyLookOf("a", "women").hair_colour).toBe("navy");
    expect(bodyLookOf("b", "women").skin_tone_chosen).toBe(false);
  });
});
