// Mock: /api/v1/designer/cueprise-store — connect, read and disconnect.
import { actorUsername, handle, jsonResponse, noContent } from "@/mocks/http";
import {
  mockConnectShop,
  mockDisconnectShop,
  mockShop,
} from "@/mocks/shop-store";

export async function GET(request: Request) {
  return handle(() => jsonResponse(mockShop(actorUsername(request))));
}

export async function PUT(request: Request) {
  return handle(async () => {
    const body = (await request.json()) as {
      api_url?: string;
      storefront_url?: string;
    };
    const who = actorUsername(request);
    mockConnectShop(who, body.api_url ?? "", body.storefront_url);
    return jsonResponse(mockShop(who));
  });
}

export async function DELETE(request: Request) {
  return handle(() => {
    mockDisconnectShop(actorUsername(request));
    return noContent();
  });
}
