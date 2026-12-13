// TEST_MODE stand-in for POST /posts/tag-suggestions (R120): the caption's
// words decide when it has any; otherwise the picture's bytes pick one of the
// seeded looks, so the same picture always answers the same tags. No model
// runs here, and the answer is never an error.
import {
  isAudience,
  TAG_VOCABULARY,
  vocabularyTags,
  type PostAudience,
} from "@/lib/post-tags";
import type { TagSuggestion } from "@/models/repositories/posts-repo";

const MAX_TAGS = 6;

const MEN =
  /\b(men|man|mens|men's|groom|groomsmen|agbada|senator|him|his|brother|boys?)\b/;
const WOMEN =
  /\b(women|woman|womens|women's|bride|bridal|bridesmaids?|gown|dress|skirt|blouse|ladies|lady|her|girls?)\b/;
const UNISEX = /\b(unisex|couple|matching|everyone)\b/;

function fromCaption(caption: string): PostAudience | null {
  const text = caption.toLowerCase();
  if (UNISEX.test(text)) return "unisex";
  const men = MEN.test(text);
  const women = WOMEN.test(text);
  if (men && women) return "unisex";
  if (men) return "men";
  if (women) return "women";
  return null;
}

/** The vocabulary words a caption names, in vocabulary order. */
function tagsInCaption(caption: string): string[] {
  const text = caption.toLowerCase().replace(/[-\s]+/g, " ");
  return vocabularyTags(TAG_VOCABULARY).filter((tag) =>
    new RegExp(`\\b${tag.replace(/-/g, " ")}\\b`).test(text),
  );
}

function checksum(data: string): number {
  let sum = 0;
  for (let i = 0; i < data.length; i += 97)
    sum = (sum * 31 + data.charCodeAt(i)) % 1_000_003;
  return sum;
}

/**
 * The suggestion for a post's pictures ([pictures] are their base64 bytes)
 * and caption, drawn from the seeded [looks] when the caption says nothing.
 */
export function suggestTags(
  caption: string,
  pictures: readonly string[],
  looks: readonly { style_tags: readonly string[] }[],
): TagSuggestion {
  const audience = fromCaption(caption);
  const named = tagsInCaption(caption);
  if (audience !== null || named.length > 0) {
    return {
      audience,
      tags: named.slice(0, MAX_TAGS),
      vocabulary: TAG_VOCABULARY,
    };
  }
  const tagged = looks.filter((l) => l.style_tags.some(isAudience));
  if (tagged.length === 0 || pictures.length === 0) {
    return { audience: null, tags: [], vocabulary: TAG_VOCABULARY };
  }
  const look = tagged[checksum(pictures[0]!) % tagged.length]!;
  const words = new Set(vocabularyTags(TAG_VOCABULARY));
  return {
    audience: look.style_tags.find(isAudience) ?? null,
    tags: look.style_tags.filter((t) => words.has(t)).slice(0, MAX_TAGS),
    vocabulary: TAG_VOCABULARY,
  };
}
