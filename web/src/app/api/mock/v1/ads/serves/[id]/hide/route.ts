// Mock: POST /api/v1/ads/serves/{id}/hide (api.md §2.10).
import { handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { hideStoryAd } from "@/mocks/stories";

export async function POST(
  _request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  const { id } = await params;
  return handle(() => {
    hideStoryAd(getStore(), id);
    return noContent();
  });
}
