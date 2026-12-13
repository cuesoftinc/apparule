// Mock: POST /api/v1/live/{id}/looks/{look}/show: this look is on the runway now.
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getLiveScale } from "@/mocks/live-scale-store";

type Params = { params: Promise<{ id: string; look: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { id, look } = await params;
    getLiveScale().showLook(actorUsername(request), id, look);
    return noContent();
  });
}
