"use client";

// Settings controller (B7 + sub-screens): notification prefs (optimistic
// toggles persisted via PATCH /me), consent history, data export, and the
// delete-all request (Account & data — the B4 rights links resolve here).
import { useCallback, useEffect, useState } from "react";
import type {
  Account,
  ConsentRecord,
  NotificationPrefs,
  PrivacyPrefs,
} from "@/models";
import { accountRepo } from "@/models/repositories/account-repo";

/**
 * `onSaved` receives every account a save returns, so the signed-in copy the
 * rail and the profile links read follows a rename at once.
 */
export function useSettings(onSaved?: (account: Account) => void) {
  const [account, setAccount] = useState<Account | null>(null);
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

  /** Optimistic per-event toggle (MI-18) — rolls back on failure. */
  const setPref = useCallback(
    async (key: keyof NotificationPrefs, value: boolean) => {
      let previous: boolean | null = null;
      setAccount((a) => {
        if (!a) return a;
        previous = a.notification_prefs[key];
        return {
          ...a,
          notification_prefs: { ...a.notification_prefs, [key]: value },
        };
      });
      try {
        const updated = await accountRepo.updateMe({
          notification_prefs: { [key]: value },
        });
        saved(updated);
      } catch {
        setAccount((a) =>
          a && previous !== null
            ? {
                ...a,
                notification_prefs: {
                  ...a.notification_prefs,
                  [key]: previous,
                },
              }
            : a,
        );
        throw new Error("pref_failed");
      }
    },
    [saved],
  );

  /** Optimistic privacy toggle (MI-18) — rolls back on failure. */
  const setPrivacyPref = useCallback(
    async (key: keyof PrivacyPrefs, value: boolean) => {
      let previous: boolean | null = null;
      setAccount((a) => {
        if (!a) return a;
        previous = a.privacy_prefs[key];
        return { ...a, privacy_prefs: { ...a.privacy_prefs, [key]: value } };
      });
      try {
        const updated = await accountRepo.updateMe({
          privacy_prefs: { [key]: value },
        });
        saved(updated);
      } catch {
        setAccount((a) =>
          a && previous !== null
            ? { ...a, privacy_prefs: { ...a.privacy_prefs, [key]: previous } }
            : a,
        );
        throw new Error("pref_failed");
      }
      // A grant or withdrawal is a new consent record: the history shows it now.
      if (key === "model_training") {
        await accountRepo.consent().then(setConsent, () => undefined);
      }
    },
    [saved],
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
