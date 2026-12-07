// Mock: POST/DELETE /api/v1/follows/{designer} — idempotent (MI-7).
import { actorUsername, handle, noContent } from "@/mocks/http";
import { getStore } from "@/mocks/store";
import { getReelsStore } from "@/mocks/reels-store";
import { getLiveStore } from "@/mocks/live-store";

type Params = { params: Promise<{ designer: string }> };

export async function POST(request: Request, { params }: Params) {
  return handle(async () => {
    const { designer } = await params;
    if (getReelsStore().knowsDesigner(designer)) {
      getReelsStore().setFollow(designer, true);
    } else if (getLiveStore().knowsHost(designer)) {
      getLiveStore().setFollow(actorUsername(request), designer, true);
    } else {
      getStore().setFollow(actorUsername(request), designer, true);
    }
    return noContent();
  });
}

export async function DELETE(request: Request, { params }: Params) {
  return handle(async () => {
    const { designer } = await params;
    if (getReelsStore().knowsDesigner(designer)) {
      getReelsStore().setFollow(designer, false);
    } else if (getLiveStore().knowsHost(designer)) {
      getLiveStore().setFollow(actorUsername(request), designer, false);
    } else {
      getStore().setFollow(actorUsername(request), designer, false);
    }
    return noContent();
  });
}
