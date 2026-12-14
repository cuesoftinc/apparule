// Server-side read of a post for the /p/{id} link preview (OpenGraph and
// Twitter tags). Runs in the Next server, never the browser: it asks
// api/common for the post the way a visitor without a session does, and a post
// that is not publicly readable (private, hidden, deleted, not ready) is null.
import { env } from "@/config/env";
import { missingFor, readAsVisitor, type CallerHeaders } from "./visitor-read";

export type { CallerHeaders } from "./visitor-read";

/** The parts of a post or Reel a link preview reads. */
export interface PostPreview {
  designer: { username: string; display_name?: string };
  caption?: string;
  media?: {
    url: string;
    alt_text?: string;
    width?: number;
    height?: number;
  }[];
  playback?: { poster_url?: string | null };
}

const POST_ID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const MOCK_ID = /^[\w.-]{1,64}$/;

/** Whether an address segment can be a post: an id, or in TEST_MODE the mock's ids. */
export const isPostId = (id: string): boolean =>
  env.testMode ? MOCK_ID.test(id) : POST_ID.test(id);

export const postPreviewRepo = {
  /** GET /v1/posts/{id} as a reader with no session; null for anything but a 200. */
  async get(id: string, caller: CallerHeaders): Promise<PostPreview | null> {
    if (!isPostId(id)) return null;
    const body = await readAsVisitor<PostPreview>(`/posts/${id}`, caller);
    return body?.designer?.username ? body : null;
  },

  /** True when the address cannot be a post or the API answers 404 for it, to a visitor and to the caller. */
  async missing(id: string, caller: CallerHeaders): Promise<boolean> {
    if (!isPostId(id)) return true;
    return missingFor(`/posts/${id}`, caller);
  },
};
