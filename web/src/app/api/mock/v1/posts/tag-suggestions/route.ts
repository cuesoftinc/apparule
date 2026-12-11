// Mock: POST /api/v1/posts/tag-suggestions (R120): the composer's suggested
// audience and tags for 1 to 4 uploaded pictures and the caption. Answers
// the controlled vocabulary even when it has no suggestion.
import {
  actorUsername,
  handle,
  jsonResponse,
  MockApiError,
  readJson,
} from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { suggestTags } from "@/mocks/tag-suggestions";

interface SuggestionBody {
  media?: { media_id?: string }[];
  caption?: string;
}

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<SuggestionBody>(request);
    actorUsername(request);
    const store = getStore();
    const ids = (body.media ?? []).map((m) => m.media_id);
    if (ids.length < 1 || ids.length > 4 || ids.some((id) => !id)) {
      throw new MockApiError(
        "validation_failed",
        "Send 1 to 4 uploaded pictures",
        422,
      );
    }
    const pictures = ids.map((id) => {
      try {
        return store.getMedia(id!).data;
      } catch {
        throw new MockApiError(
          "validation_failed",
          "A picture was not uploaded for a post",
          422,
        );
      }
    });
    return jsonResponse(suggestTags(body.caption ?? "", pictures, store.posts));
  });
}
