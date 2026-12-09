// Mock: POST /api/v1/me/model-profile/portfolio — add a walk or a shoot.
import { actorUsername, handle, jsonResponse, readJson } from "@/mocks/http";
import { getModelsStore } from "@/mocks/models-store";
import type { PortfolioWrite } from "@/models/entities/modelling";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<PortfolioWrite>(request);
    return jsonResponse(
      getModelsStore().addPortfolio(actorUsername(request), body),
      201,
    );
  });
}
