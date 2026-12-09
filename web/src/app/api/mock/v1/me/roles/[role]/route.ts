// Mock: PUT/DELETE /api/v1/me/roles/{role}: switch the organiser or model role on or off.
import { actorUsername, handle, jsonResponse } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";
import type { AccountRole } from "@/models/entities/account";

type Ctx = { params: Promise<{ role: string }> };

export async function PUT(request: Request, { params }: Ctx) {
  return handle(async () => {
    const { role } = await params;
    return jsonResponse({
      roles: getModelsStore().enableRole(
        actorUsername(request),
        role as AccountRole,
      ),
    });
  });
}

export async function DELETE(request: Request, { params }: Ctx) {
  return handle(async () => {
    const { role } = await params;
    return jsonResponse({
      roles: getModelsStore().disableRole(
        actorUsername(request),
        role as AccountRole,
      ),
    });
  });
}
