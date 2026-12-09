// A designer's connected Cueprise store (docs/api: /profiles/{u}/shop and
// /designer/cueprise-store).
import { apiFetch } from "@/lib/api";
import type { Shop } from "../entities/shop";

export const shopRepo = {
  /** A designer's Shop tab. */
  get: (username: string) =>
    apiFetch<Shop>(`/v1/profiles/${encodeURIComponent(username)}/shop`),
  /** The signed-in designer's own connection. */
  mine: () => apiFetch<Shop>("/v1/designer/cueprise-store"),
  connect: (apiUrl: string, storefrontUrl?: string) =>
    apiFetch<unknown>("/v1/designer/cueprise-store", {
      method: "PUT",
      json: {
        api_url: apiUrl,
        ...(storefrontUrl ? { storefront_url: storefrontUrl } : {}),
      },
    }),
  disconnect: () =>
    apiFetch<void>("/v1/designer/cueprise-store", { method: "DELETE" }),
};
