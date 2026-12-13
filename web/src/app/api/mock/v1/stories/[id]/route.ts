// Mock: DELETE /api/v1/stories/{id} — the author removes a story at once.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { deleteStory } from "@/mocks/stories";

export async function DELETE(
  request: Request,
  { params }: { params: Promise<{ id: string }> },
) {
  return handle(async () => {
    const { id } = await params;
    deleteStory(getStore(), id, actorUsername(request));
    return noContent();
  });
}
