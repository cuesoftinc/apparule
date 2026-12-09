// Mock: GET /api/v1/profiles/{username}/reposts — the Reposts tab: posts and
// Reels the account reposted, newest first.
import { actorUsername, handle, jsonResponse, paginate } from "@/mocks/http";
import { getReelsStore } from "@/mocks/reels-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ username: string }> };

export async function GET(request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    const viewer = actorUsername(request);
    const posts = getStore().repostedPostsBy(username, viewer);
    const reels = viewer === username ? getReelsStore().repostedReels() : [];
    return jsonResponse(paginate([...reels, ...posts], new URL(request.url)));
  });
}
