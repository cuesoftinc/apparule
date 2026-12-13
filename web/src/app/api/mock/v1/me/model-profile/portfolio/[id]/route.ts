// Mock: DELETE /api/v1/me/model-profile/portfolio/{id}
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";

type Params = { params: Promise<{ id: string }> };

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { id } = await params;
    getModelsStore().removePortfolio(actorUsername(request), id);
    return noContent();
  });
}
