"use client";

// Payout Account (B8, C13): bank and account number, the Paystack
// resolution states (resolving, resolved name, mismatch, failed after 3
// tries), then Confirm Account attaches it.
import { useCallback, useState } from "react";
import type { BankResolution, DesignerProfile } from "@/models";
import { ApiError } from "@/lib/api";
import { designerRepo } from "@/models/repositories/designer-repo";
import { SUPPORT_PATH } from "@/lib/support";
import { N_ } from "@/i18n/marker";

export type ResolutionState =
  | { phase: "idle" }
  | { phase: "resolving" }
  | { phase: "resolved"; resolution: BankResolution }
  | { phase: "failed"; message: string }
  /** The API never takes payout details for this account (403
   * payouts_unavailable): final, so no retry and no fail counted. */
  | { phase: "unavailable"; message: string };

export const SUPPORT_URL = SUPPORT_PATH;
/** Retry plus a support link after 3 resolution fails (pages.md B8). */
export const MAX_RESOLUTION_FAILS = 3;

const FAILED_AFTER_TRIES = N_("We couldn't verify this account after 3 tries.");

export function usePayoutAccount() {
  const [resolution, setResolution] = useState<ResolutionState>({
    phase: "idle",
  });
  const [failCount, setFailCount] = useState(0);
  const [attaching, setAttaching] = useState(false);
  const [attachError, setAttachError] = useState<string | null>(null);

  const failed = useCallback((e: unknown, fallback: string) => {
    if (e instanceof ApiError && e.details?.reason === "payouts_unavailable") {
      setResolution({ phase: "unavailable", message: e.message });
      return;
    }
    setFailCount((n) => n + 1);
    setResolution({
      phase: "failed",
      message: e instanceof ApiError ? e.message : fallback,
    });
  }, []);

  const resolve = useCallback(
    async (bankCode: string, accountNumber: string) => {
      setResolution({ phase: "resolving" });
      setAttachError(null);
      try {
        const resolved = await designerRepo.resolveBank(
          bankCode,
          accountNumber,
        );
        setResolution({ phase: "resolved", resolution: resolved });
        setFailCount(0);
      } catch (e) {
        failed(e, "Could not resolve that account number");
      }
    },
    [failed],
  );

  const reset = useCallback(() => {
    setResolution({ phase: "idle" });
    setAttachError(null);
  }, []);

  /** Confirm the resolved name and attach the payout account (KYC). */
  const attach = useCallback(async (): Promise<
    DesignerProfile["payout_account"] | null
  > => {
    if (resolution.phase !== "resolved") return null;
    setAttaching(true);
    setAttachError(null);
    try {
      return await designerRepo.attachPayoutAccount(
        resolution.resolution.bank_code,
        resolution.resolution.account_number,
      );
    } catch (e) {
      setAttachError(
        e instanceof ApiError ? e.message : "Could not attach the account",
      );
      return null;
    } finally {
      setAttaching(false);
    }
  }, [resolution]);

  const exhausted = failCount >= MAX_RESOLUTION_FAILS;
  return {
    resolution,
    resolve,
    reset,
    attach,
    attaching,
    attachError,
    failCount,
    exhausted,
    failedCopy: exhausted ? FAILED_AFTER_TRIES : null,
  };
}
