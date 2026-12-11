// Mock: GET /api/v1/ads/serves/{id}/why (api.md §2.10).
import { handle, jsonResponse } from "@/mocks/http";

export async function GET() {
  return handle(() =>
    jsonResponse({
      reasons: [
        "You follow designers who make similar looks.",
        "It is shown to people in your region.",
      ],
    }),
  );
}
