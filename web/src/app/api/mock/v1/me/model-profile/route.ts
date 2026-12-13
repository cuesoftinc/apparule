// Mock: GET/PUT /api/v1/me/model-profile — the signed-in model's own profile (model role required).
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";
import type { ModelProfileWrite } from "@/models/entities/modelling";

export async function GET(request: Request) {
  return handle(() =>
    jsonResponse(getModelsStore().mine(actorUsername(request))),
  );
}

export async function PUT(request: Request) {
  return handle(async () => {
    const body = await readJson<ModelProfileWrite>(request);
    return jsonResponse(
      getModelsStore().saveMine(actorUsername(request), body),
    );
  });
}
