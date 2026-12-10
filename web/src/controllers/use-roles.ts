"use client";

// Account roles (R2, R23, R24): the signed-in account's roles with enable and
// disable. Organiser needs an 18 and over account; model is open to everyone.
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import type { AccountRole } from "@/models/entities/account";
import { rolesRepo } from "@/models/repositories/roles-repo";
import { useLoad } from "./use-load";
import { N_ } from "@/i18n/marker";

export const ROLE_LABEL: Record<AccountRole, string> = {
  organiser: N_("Organiser"),
  model: N_("Model"),
  press: N_("Press"),
  buyer: N_("Buyer"),
};

export const ROLE_BLURB: Record<AccountRole, string> = {
  organiser: N_(
    "List events, sell tickets, invite designers and go live. For accounts aged 18 and over.",
  ),
  model: N_(
    "Get a portfolio profile, be booked by designers and organisers, and be tagged in looks.",
  ),
  press: N_(
    "Outlet profile and badge, event press passes, press kits and early replays. For accounts aged 18 and over.",
  ),
  buyer: N_(
    "Store details and badge, wholesale collections and line sheet inquiries. For accounts aged 18 and over.",
  ),
};

export const MINOR_ORGANISER_REASON = N_(
  "Organiser accounts are for people aged 18 and over.",
);

/** Whether the account may switch `role` on, and the quiet reason when not. */
export function roleBlockedReason(
  role: AccountRole,
  ageBand: "13_17" | "18_plus" | null,
): string | null {
  return role !== "model" && ageBand === "13_17"
    ? MINOR_ORGANISER_REASON
    : null;
}

export function hasRole(roles: AccountRole[], role: AccountRole): boolean {
  return roles.includes(role);
}

export function useRoles() {
  const { state, update, reload } = useLoad(rolesRepo.get, "roles");
  const [busy, setBusy] = useState<AccountRole | null>(null);
  const [failure, setFailure] = useState<string | null>(null);

  const roles: AccountRole[] = state.status === "ready" ? state.data.roles : [];
  const ageBand = state.status === "ready" ? state.data.age_band : null;

  const change = useCallback(
    async (role: AccountRole, on: boolean) => {
      setFailure(null);
      setBusy(role);
      try {
        const saved = await (on
          ? rolesRepo.enable(role)
          : rolesRepo.disable(role));
        update((current) => ({ ...current, roles: saved?.roles ?? [] }));
        return true;
      } catch (error) {
        setFailure(
          error instanceof ApiError && error.code === "age_band"
            ? MINOR_ORGANISER_REASON
            : `Couldn't ${on ? "turn on" : "turn off"} ${ROLE_LABEL[role]}`,
        );
        return false;
      } finally {
        setBusy(null);
      }
    },
    [update],
  );

  return {
    state,
    reload,
    roles,
    ageBand,
    isOrganiser: hasRole(roles, "organiser"),
    isModel: hasRole(roles, "model"),
    isPress: hasRole(roles, "press"),
    isBuyer: hasRole(roles, "buyer"),
    busy,
    failure,
    clearFailure: () => setFailure(null),
    enable: (role: AccountRole) => change(role, true),
    disable: (role: AccountRole) => change(role, false),
    blockedReason: (role: AccountRole) => roleBlockedReason(role, ageBand),
  };
}
