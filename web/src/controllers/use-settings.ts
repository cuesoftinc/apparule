"use client";

// Settings controller (B7 + sub-screens): notification prefs (optimistic
// toggles persisted via PATCH /me), consent history, data export, and the
// delete-all request (Account & data — the B4 rights links resolve here).
import { useCallback, useEffect, useRef, useState } from "react";
import type {
  Account,
  ConsentRecord,
  NotificationPrefs,
  PrivacyPrefs,
} from "@/models";
import { runIntent } from "@/lib/optimistic";
import { accountRepo } from "@/models/repositories/account-repo";

/**
 * `onSaved` receives every account a save returns, so the signed-in copy the
 * rail and the profile links read follows a rename at once.
 */
export function useSettings(onSaved?: (account: Account) => void) {
  const [account, setAccount] = useState<Account | null>(null);
  const accountRef = useRef<Account | null>(null);
  useEffect(() => {
    accountRef.current = account;
  }, [account]);
  const saved = useCallback(
    (updated: Account) => {
      setAccount(updated);
      onSaved?.(updated);
    },
    [onSaved],
  );
  const [consent, setConsent] = useState<ConsentRecord[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [exporting, setExporting] = useState(false);
  const [deleting, setDeleting] = useState(false);

  const load = useCallback(
    () =>
      Promise.all([accountRepo.me(), accountRepo.consent()]).then(
        ([me, consentRecords]) => {
          setAccount(me);
          setConsent(consentRecords);
          setError(null);
          setLoading(false);
        },
        (e: unknown) => {
          setError(e instanceof Error ? e.message : "Failed to load settings");
          setLoading(false);
        },
      ),
    [],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    setError(null);
    return load();
  }, [load]);

  /** One toggle of a prefs group: the wanted value shows at once, the final one is saved. */
  const setGroupPref = useCallback(
    async (
      group: "notification_prefs" | "privacy_prefs",
      key: string,
      value: boolean,
    ) => {
      const read = (a: Account | null) =>
        Boolean((a?.[group] as unknown as Record<string, boolean>)?.[key]);
      const set = (next: boolean) =>
        setAccount((a) =>
          a ? { ...a, [group]: { ...(a[group] as object), [key]: next } } : a,
        );
      await runIntent<boolean, boolean, Account>({
        key: `pref:${group}:${key}`,
        desired: value,
        read: () => read(accountRef.current),
        wireOf: (state) => state,
        project: (_confirmed, want) => want,
        apply: set,
        send: (want) => accountRepo.updateMe({ [group]: { [key]: want } }),
        reconcile: (updated, projected) => {
          onSaved?.(updated);
          return projected;
        },
        failure: () => new Error("pref_failed"),
      });
    },
    [onSaved],
  );

  /** Optimistic per-event toggle (MI-18) — rolls back on failure. */
  const setPref = useCallback(
    (key: keyof NotificationPrefs, value: boolean) =>
      setGroupPref("notification_prefs", key, value),
    [setGroupPref],
  );

  /** Optimistic privacy toggle (MI-18) — rolls back on failure. */
  const setPrivacyPref = useCallback(
    async (key: keyof PrivacyPrefs, value: boolean) => {
      await setGroupPref("privacy_prefs", key, value);
      // A grant or withdrawal is a new consent record: the history shows it now.
      if (key === "model_training") {
        await accountRepo.consent().then(setConsent, () => undefined);
      }
    },
    [setGroupPref],
  );

  /** Profile location (X-10 tier 1) + display fields via PATCH /me. */
  const updateAccount = useCallback(
    async (patch: Parameters<typeof accountRepo.updateMe>[0]) => {
      const updated = await accountRepo.updateMe(patch);
      saved(updated);
      return updated;
    },
    [saved],
  );

  /** "Download my data" — returns the export blob URL for the view. */
  const exportData = useCallback(async (): Promise<string> => {
    setExporting(true);
    try {
      const data = await accountRepo.exportData();
      const blob = new Blob([JSON.stringify(data, null, 2)], {
        type: "application/json",
      });
      return URL.createObjectURL(blob);
    } finally {
      setExporting(false);
    }
  }, []);

  /** "Delete all" — confirm-gated in the view. */
  const requestDeletion = useCallback(async () => {
    setDeleting(true);
    try {
      const updated = await accountRepo.requestDeletion();
      saved(updated);
      return updated;
    } finally {
      setDeleting(false);
    }
  }, [saved]);

  /** A newer signed-in copy read elsewhere (designer onboarding) replaces this one. */
  const adopt = useCallback((next: Account) => {
    setAccount((current) =>
      current !== null && current.id === next.id ? next : current,
    );
  }, []);

  return {
    account,
    consent,
    loading,
    error,
    reload,
    setPref,
    setPrivacyPref,
    updateAccount,
    exportData,
    exporting,
    requestDeletion,
    deleting,
    adopt,
  };
}
