// Mock: POST /api/v1/posts — designer, KYC-gated (api.md §5); with
// `kind: "reel"` one video becomes a Reel that waits for its transcode (§2.7).
import {
  actorUsername,
  handle,
  jsonResponse,
  MockApiError,
  readJson,
} from "@/mocks/http";
import { lookTitle } from "@/lib/look-title";
import { getReelsStore } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

interface PostBody {
  kind?: "post" | "reel";
  caption?: string;
  style_tags?: string[];
  base_price_cents?: number | null;
  price?: { amount_minor: number; currency: string };
  turnaround_days?: number;
  garment_length_cm?: number;
  media?: { url?: string; media_id?: string; alt_text: string }[];
  look_post_id?: string;
  duration_ms?: number;
}

const REELS_PER_DAY = 20;

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<PostBody>(request);
    const username = actorUsername(request);
    const store = getStore();
    if (body.kind === "reel") {
      const account = store.accountByUsername(username);
      if (!account.designer.enabled) {
        throw new MockApiError("forbidden", "Reels are for designers", 403, {
          reason: "designer_required",
        });
      }
      const mediaId = body.media?.[0]?.media_id;
      if (!mediaId || body.media?.length !== 1) {
        throw new MockApiError(
          "validation_failed",
          "A Reel carries exactly one video",
          422,
        );
      }
      store.getMedia(mediaId);
      const reels = getReelsStore();
      if (reels.countToday(username) >= REELS_PER_DAY) {
        throw new MockApiError(
          "rate_limited",
          "You've reached today's limit of posts",
          429,
        );
      }
      let look:
        | { title: string; price?: { amount_minor: number; currency: string } }
        | undefined;
      if (body.look_post_id) {
        const post = store.posts.find(
          (p) => p.id === body.look_post_id && p.designer.username === username,
        );
        if (!post) throw new MockApiError("not_found", "Look not found", 404);
        look = {
          title: lookTitle(post.caption),
          price:
            post.base_price_cents === null
              ? undefined
              : {
                  amount_minor: post.base_price_cents,
                  currency: post.currency,
                },
        };
      }
      const designer = store.designerByUsername(username);
      const reel = reels.create({
        designer: {
          id: account.id,
          username,
          display_name: account.display_name,
          avatar_url: account.avatar_url ?? designer?.avatar_url ?? null,
          is_designer: true,
          verified: designer?.verified,
        },
        caption: body.caption?.trim() || undefined,
        look_title: look?.title,
        price: look?.price,
        poster_url: `/api/mock/v1/media/${mediaId}`,
        duration_ms: body.duration_ms ?? 0,
      });
      return jsonResponse(reel, 202);
    }
    const post = store.createPost(username, {
      caption: body.caption ?? "",
      style_tags: body.style_tags ?? [],
      base_price_cents: body.price
        ? body.price.amount_minor
        : (body.base_price_cents ?? null),
      currency: body.price?.currency,
      turnaround_days: body.turnaround_days ?? 14,
      garment_length_cm: body.garment_length_cm,
      media: (body.media ?? []).map((m) => ({
        url: m.url ?? `/api/mock/v1/media/${m.media_id}`,
        alt_text: m.alt_text,
      })),
    });
    return jsonResponse(post, 201);
  });
}
