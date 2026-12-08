// Consent to the terms and privacy notice is the "By continuing you agree"
// line on sign-in (ruling C116, flows/trust-safety.md §3). The web records the
// same two documents and version the phone does, once per account.
import { ApiError } from "@/lib/api";
import type { Account, ConsentRecord } from "../entities/account";
import { accountRepo } from "./account-repo";

/** The version the phone records (measurement_repository_api.dart `_consentVersion`). */
export const CONSENT_VERSION = "1";

type ConsentDocument = "tos" | "privacy";
const DOCUMENTS: readonly ConsentDocument[] = ["tos", "privacy"];

type ConsentAccount = Pick<
  Account,
  "id" | "age_band" | "parent_consent" | "consent"
>;

/** Documents recorded in this tab, so a stale account copy never writes twice. */
const recorded = new Map<string, Set<ConsentDocument>>();
const inFlight = new Map<string, Promise<ConsentRecord[]>>();

/** Forget this tab's writes; tests only. */
export function resetConsentWrites(): void {
  recorded.clear();
  inFlight.clear();
}

/**
 * The documents still to record for an account: none before the age step is
 * answered, and none while a 13 to 17 account waits for its parent's
 * approval (the API refuses it with parent_consent_pending).
 */
export function missingConsent(account: ConsentAccount): ConsentDocument[] {
  if (account.age_band === null) return [];
  if (
    account.age_band === "13_17" &&
    account.parent_consent?.state !== "approved"
  ) {
    return [];
  }
  const done = recorded.get(account.id);
  const have = new Set((account.consent ?? []).map((c) => c.document));
  return DOCUMENTS.filter((d) => !have.has(d) && !done?.has(d));
}

/**
 * Records the missing documents for a signed-in account and resolves the new
 * records. Never rejects: a failed write leaves the rest for the next sign-in
 * or the next action that needs consent.
 */
export function recordConsentOnce(
  account: ConsentAccount,
): Promise<ConsentRecord[]> {
  const running = inFlight.get(account.id);
  if (running) return running;
  const missing = missingConsent(account);
  if (missing.length === 0) return Promise.resolve([]);
  const records: ConsentRecord[] = [];
  const job = (async () => {
    try {
      for (const document of missing) {
        records.push(
          await accountRepo.recordConsent(document, CONSENT_VERSION),
        );
        const done = recorded.get(account.id) ?? new Set<ConsentDocument>();
        recorded.set(account.id, done.add(document));
      }
    } catch {
      // the next sign-in or consent_required retries what is left
    } finally {
      inFlight.delete(account.id);
    }
    return records;
  })();
  inFlight.set(account.id, job);
  return job;
}

/** Merges new records into an account's list, the newest per document. */
export function withConsent<T extends Pick<Account, "consent">>(
  account: T,
  records: readonly ConsentRecord[],
): T {
  if (records.length === 0) return account;
  const replaced = new Set(records.map((r) => r.document));
  return {
    ...account,
    consent: [
      ...(account.consent ?? []).filter((c) => !replaced.has(c.document)),
      ...records,
    ],
  };
}

/**
 * Runs a call the API gates on consent; on consent_required it reads the
 * account again, records only the documents it is missing, and runs the call
 * once more. With nothing left to record the refusal stands.
 */
export async function afterConsent<T>(call: () => Promise<T>): Promise<T> {
  try {
    return await call();
  } catch (error) {
    if (!(error instanceof ApiError) || error.code !== "consent_required") {
      throw error;
    }
    const account = await accountRepo.me().catch(() => null);
    if (!account) throw error;
    const records = await recordConsentOnce(account);
    if (records.length === 0) throw error;
    return call();
  }
}
