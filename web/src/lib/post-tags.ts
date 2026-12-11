// The words a post is tagged with (R120): the audience, then garment,
// occasion and fabric from the server's controlled vocabulary
// (`POST /posts/tag-suggestions` answers the same lists).
export type PostAudience = "women" | "men" | "unisex";

export interface TagVocabulary {
  audience: PostAudience[];
  garment: string[];
  occasion: string[];
  fabric: string[];
}

/** The vocabulary the composer shows until, or without, the server's answer. */
export const TAG_VOCABULARY: TagVocabulary = {
  audience: ["women", "men", "unisex"],
  garment: [
    "dress",
    "gown",
    "suit",
    "agbada",
    "kaftan",
    "skirt",
    "blouse",
    "trousers",
    "jacket",
    "coat",
    "jumpsuit",
    "top",
    "shirt",
    "two-piece",
    "headwear",
    "shoes",
    "bag",
    "accessories",
  ],
  occasion: [
    "wedding",
    "bridal",
    "traditional",
    "evening",
    "casual",
    "office",
    "party",
  ],
  fabric: [
    "ankara",
    "aso-oke",
    "lace",
    "silk",
    "denim",
    "leather",
    "cotton",
    "linen",
    "adire",
  ],
};

/** A tag as the API stores it: lower case, words joined by hyphens. */
export function normaliseTag(raw: string): string {
  return raw.trim().toLowerCase().replace(/\s+/g, "-");
}

/** A tag as a chip reads it: "aso-oke" is "Aso Oke". */
export function tagLabel(tag: string): string {
  return tag
    .split("-")
    .filter(Boolean)
    .map((word) => word.charAt(0).toUpperCase() + word.slice(1))
    .join(" ");
}

/** Every word the vocabulary offers as a tag, in its order. */
export function vocabularyTags(vocabulary: TagVocabulary): string[] {
  return [...vocabulary.garment, ...vocabulary.occasion, ...vocabulary.fabric];
}

/** True for a word the API reads as the audience. */
export function isAudience(tag: string): tag is PostAudience {
  return tag === "women" || tag === "men" || tag === "unisex";
}
