// Account roles — PUT and DELETE /api/v1/me/roles/{role}; the list rides on GET /me.
import { apiFetch } from "@/lib/api";
import type { AccountRole } from "../entities/account";
import { accountRepo } from "./account-repo";

export interface RolesSnapshot {
  roles: AccountRole[];
  age_band: "13_17" | "18_plus" | null;
}

export const rolesRepo = {
  /** The signed-in account's roles and age band, from GET /me. */
  get: async (): Promise<RolesSnapshot> => {
    const me = await accountRepo.me();
    return { roles: me.roles ?? [], age_band: me.age_band ?? null };
  },

  /** Idempotent; organiser is refused for a minor with the `age_band` code. */
  enable: (role: AccountRole) =>
    apiFetch<{ roles: AccountRole[] }>(`/v1/me/roles/${role}`, {
      method: "PUT",
    }),

  disable: (role: AccountRole) =>
    apiFetch<{ roles: AccountRole[] }>(`/v1/me/roles/${role}`, {
      method: "DELETE",
    }),
};
