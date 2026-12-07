// Capabilities repository — GET /api/v1/capabilities (public, booleans only).
import { apiFetch } from "@/lib/api";
import { readCapabilities, type Capabilities } from "../entities/capabilities";

export const capabilitiesRepo = {
  /** Which optional parts the server runs; an absent key reads as on. */
  get: async (): Promise<Capabilities> =>
    readCapabilities(await apiFetch<unknown>("/v1/capabilities")),
};
