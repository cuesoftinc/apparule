// Mock: GET /api/v1/profiles/{username}/shop — the Shop tab.
import { handle, jsonResponse } from "@/mocks/http";
import { mockShop } from "@/mocks/shop-store";
import { getStore } from "@/mocks/store";

type Params = { params: Promise<{ username: string }> };

export async function GET(_request: Request, { params }: Params) {
  return handle(async () => {
    const { username } = await params;
    getStore().accountByUsername(username);
    return jsonResponse(mockShop(username));
  });
}
