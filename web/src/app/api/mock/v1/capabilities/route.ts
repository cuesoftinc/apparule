// Mock: GET /api/v1/capabilities — TEST_MODE keeps every part available.
import { handle, jsonResponse } from "@/mocks/http";
import { ALL_CAPABILITIES } from "@/models/entities/capabilities";

export async function GET() {
  // The API's capability.Report also names parts the web does not gate on.
  return handle(() =>
    jsonResponse({
      ...ALL_CAPABILITIES,
      buy_promotion: true,
      try_on_render: true,
      body_views: true,
      try_on_3d: true,
    }),
  );
}
