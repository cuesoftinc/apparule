// Mock: POST /api/v1/media/appeals — ask for a review of a photo the upload
// gate was unsure about (docs/flows/upload-gate.md).
import { handle, jsonResponse, MockApiError, readJson } from "@/mocks/http";
import { fileAppeal } from "@/mocks/upload-gate";

export async function POST(request: Request) {
  return handle(async () => {
    const body = await readJson<{ appeal_token?: string }>(request);
    if (!body.appeal_token) {
      throw new MockApiError(
        "validation_failed",
        "appeal_token is required",
        422,
      );
    }
    return jsonResponse(fileAppeal(body.appeal_token));
  });
}
