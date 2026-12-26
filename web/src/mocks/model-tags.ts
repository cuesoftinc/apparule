// The model tags on each post, read by the main store when it builds a post.
import type { AccountRef } from "@/models/entities/reel";

const KEY = Symbol.for("apparule.mock-model-tags");
type Tagged = typeof globalThis & { [KEY]?: Map<string, AccountRef[]> };

const person = (id: string, username: string, name: string): AccountRef => ({
  id,
  username,
  display_name: name,
  avatar_url: null,
  is_designer: false,
  verified: false,
});

const SEED_PEOPLE: Record<string, AccountRef> = {
  "ada.eze": person("acc-ada", "ada.eze", "Ada Eze"),
  "funmi.b": person("acc-funmi", "funmi.b", "Funmi Balogun"),
  "chidi.n": person("acc-chidi", "chidi.n", "Chidi Nwosu"),
  "zainab.k": person("acc-zainab", "zainab.k", "Zainab Kassim"),
};

/** Post id to the models tagged in the seeded looks, in tag order. */
export const SEED_MODEL_TAGS: Record<string, string[]> = {
  "post-ankara-gown": ["ada.eze", "funmi.b"],
  "post-bridal-gown": ["funmi.b"],
  "post-agbada": ["chidi.n"],
  "post-runway-orange": ["ada.eze", "zainab.k"],
};

export function modelTagRegistry(): Map<string, AccountRef[]> {
  const g = globalThis as Tagged;
  if (!g[KEY]) {
    g[KEY] = new Map(
      Object.entries(SEED_MODEL_TAGS).map(([postId, names]) => [
        postId,
        names.map((n) => ({ ...SEED_PEOPLE[n] })),
      ]),
    );
  }
  return g[KEY];
}

/** The models tagged in a post; empty when none. */
export function modelTagsFor(postId: string): AccountRef[] {
  return modelTagRegistry().get(postId) ?? [];
}
