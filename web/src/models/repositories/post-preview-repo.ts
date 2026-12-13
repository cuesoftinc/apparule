// Server-side read of a post for the /p/{id} link preview (OpenGraph and
// Twitter tags). Runs in the Next server, never the browser: it asks
// api/common for the post the way a visitor without a session does, and a post
// that is not publicly readable (private, hidden, deleted, not ready) is null.
import { env, serverEnv } from "@/config/env";
import {
  CLIENT_ADDRESS_HEADER,
  clientAddressHeader,
} from "@/lib/client-address";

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

/** The request headers the caller's address is read from. */
export interface CallerHeaders {
  get(name: string): string | null;
}

const TIMEOUT_MS = 4000;
const POST_ID = /^[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
const MOCK_ID = /^[\w.-]{1,64}$/;

/** Whether an address segment can be a post: an id, or in TEST_MODE the mock's ids. */
export const isPostId = (id: string): boolean =>
  env.testMode ? MOCK_ID.test(id) : POST_ID.test(id);

/** Where the post is read: the API, or the in-app mock in TEST_MODE. */
const postUrl = (id: string, caller: CallerHeaders): string | null => {
  if (env.testMode) {
    if (!MOCK_ID.test(id)) return null;
    const host = caller.get("host");
    if (!host) return null;
    const proto = caller.get("x-forwarded-proto") ?? "http";
    return `${proto}://${host}/api/mock/v1/posts/${id}`;
  }
  if (!POST_ID.test(id)) return null;
  const { apiUrl } = serverEnv();
  return apiUrl ? `${apiUrl}/api/v1/posts/${id}` : null;
};

export const postPreviewRepo = {
  /** GET /v1/posts/{id} as a reader with no session; null for anything but a 200. */
  async get(id: string, caller: CallerHeaders): Promise<PostPreview | null> {
    const url = postUrl(id, caller);
    if (!url) return null;
    const { trustedProxyHops, clientAddressSecret, originProofSecret } =
      serverEnv();
    // Common counts anonymous reads per caller address; without the signed
    // address every link preview would share this server's one allowance.
    const address = env.testMode
      ? null
      : clientAddressHeader(
          caller,
          trustedProxyHops,
          clientAddressSecret,
          originProofSecret,
        );
    try {
      const res = await fetch(url, {
        headers: address ? { [CLIENT_ADDRESS_HEADER]: address } : {},
        cache: "no-store",
        signal: AbortSignal.timeout(TIMEOUT_MS),
      });
      if (!res.ok) return null;
      const body = (await res.json()) as PostPreview;
      return body?.designer?.username ? body : null;
    } catch {
      return null;
    }
  },
};
