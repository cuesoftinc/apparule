// The mock's saved 3D body looks, by account; the real API keeps them on the customer (PUT /me/body/look).
import type { BodyLook, BodyLookInput } from "@/models/entities/body-model";

const looksKey = Symbol.for("apparule.mock-body-looks");
type GlobalWithLooks = typeof globalThis & {
  [looksKey]?: Map<string, BodyLookInput>;
};

function looks(): Map<string, BodyLookInput> {
  const g = globalThis as GlobalWithLooks;
  if (!g[looksKey]) g[looksKey] = new Map();
  return g[looksKey];
}

const DEFAULT_HAIR = { women: "bob", men: "low_cut", neutral: "crop" } as const;
const WRAPS = ["hijab", "head_wrap"];
const HAIR = [
  "black",
  "dark_brown",
  "brown",
  "auburn",
  "burgundy",
  "blonde",
  "grey",
  "white",
];
const FABRIC = ["ivory", "black", "navy", "sage", "terracotta", "dusty_rose"];

/** What the body wears: the saved choices over the defaults of the sex; a colour that does not suit the style falls back. */
export function bodyLookOf(
  username: string,
  sex: keyof typeof DEFAULT_HAIR,
): BodyLook {
  const saved = looks().get(username) ?? {};
  const hair = saved.hair ?? DEFAULT_HAIR[sex];
  const wrap = WRAPS.includes(hair);
  const colours = wrap ? FABRIC : HAIR;
  const colour =
    saved.hair_colour && colours.includes(saved.hair_colour)
      ? saved.hair_colour
      : wrap
        ? "ivory"
        : "black";
  return {
    hair,
    hair_colour: colour,
    skin_tone: saved.skin_tone ?? "medium",
    skin_tone_chosen: saved.skin_tone !== undefined,
    skin_tone_source: saved.skin_tone !== undefined ? "chosen" : "default",
  };
}

export function saveBodyLook(username: string, input: BodyLookInput) {
  looks().set(username, { ...looks().get(username), ...input });
}

export function clearBodyLooks() {
  looks().clear();
}
