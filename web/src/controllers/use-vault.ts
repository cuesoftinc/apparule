"use client";

// Vault controller — B4 state: session history, latest values per metric,
// freshness for the MI-11 ring, manual entry (MI-13).
import { useCallback, useEffect, useMemo, useState } from "react";
import type { Freshness, Measurement, MeasurementSession } from "@/models";
import { freshnessOf } from "@/models";
import {
  latestMeasurements,
  vaultRepo,
  type ExportUnit,
} from "@/models/repositories/vault-repo";
import { uuid } from "@/lib/uuid";
import { useMorePages } from "./use-more-pages";

export function useVault() {
  const [sessions, setSessions] = useState<MeasurementSession[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  // The history reads older sessions as its end scrolls in.
  const more = useMorePages<MeasurementSession>(
    (cursor) => vaultRepo.sessions(cursor),
    (items) =>
      setSessions((prev) => [
        ...prev,
        ...items.filter((s) => !prev.some((p) => p.id === s.id)),
      ]),
  );
  const { start: startMore } = more;

  // Effect-safe fetch (react-hooks/set-state-in-effect): setState only in
  // promise callbacks; reload() re-arms loading from event handlers.
  const load = useCallback(
    () =>
      vaultRepo.sessions().then(
        (page) => {
          setSessions(page.items);
          startMore(page.next_cursor);
          setError(null);
          setLoading(false);
        },
        (e: unknown) => {
          setError(e instanceof Error ? e.message : "Failed to load vault");
          setLoading(false);
        },
      ),
    [startMore],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    setError(null);
    return load();
  }, [load]);

  /** Re-read the sessions without blanking the page (the history card). */
  const [refreshing, setRefreshing] = useState(false);
  const refresh = useCallback(() => {
    setRefreshing(true);
    return load().finally(() => setRefreshing(false));
  }, [load]);

  const latest: Measurement[] = useMemo(
    () => latestMeasurements(sessions),
    [sessions],
  );

  /** Freshness of the newest complete session (drives the MI-11 ring). */
  const freshness: Freshness | null = useMemo(() => {
    const complete = sessions.filter((s) => s.status === "complete");
    if (complete.length === 0) return null;
    const newest = complete.reduce((a, b) =>
      new Date(a.created_at) > new Date(b.created_at) ? a : b,
    );
    return freshnessOf(newest.created_at);
  }, [sessions]);

  const addManualSession = useCallback(
    async (
      measurements: { name: string; value_cm: number; to_floor?: boolean }[],
      body: { heightCm?: number | null; weightKg?: number | null } = {},
    ) => {
      // R130: the height typed beside the values also builds the 3D body.
      const session = await vaultRepo.createManualSession(
        {
          method: "manual",
          measurements,
          ...(body.heightCm != null ? { input_height_cm: body.heightCm } : {}),
          ...(body.weightKg != null ? { input_weight_kg: body.weightKg } : {}),
        },
        uuid(),
      );
      setSessions((prev) => [session, ...prev]);
      return session;
    },
    [],
  );

  /**
   * F2-5: append tape values to a measured session (PATCH
   * /sessions/{id}/measurements); the reply is the session with the
   * corrections after the scan's own rows, which stay as the original.
   */
  const correctMeasurement = useCallback(
    async (
      id: string,
      corrections: { name: string; value_cm: number; to_floor?: boolean }[],
    ) => {
      const session = await vaultRepo.appendCorrections(id, corrections);
      setSessions((prev) => prev.map((s) => (s.id === id ? session : s)));
      return session;
    },
    [],
  );

  const deleteSession = useCallback(async (id: string) => {
    await vaultRepo.deleteSession(id);
    setSessions((prev) => prev.filter((s) => s.id !== id));
  }, []);

  /**
   * F2-9 session export: POST /sessions/{id}/exports → the signed URL
   * (an inline data URL in TEST_MODE) the view hands to the browser.
   */
  const exportSession = useCallback(
    (id: string, format: "csv" | "pdf", unit: ExportUnit) =>
      vaultRepo.exportSession(id, format, unit),
    [],
  );

  return {
    sessions,
    more,
    latest,
    freshness,
    loading,
    refreshing,
    error,
    reload,
    refresh,
    addManualSession,
    correctMeasurement,
    deleteSession,
    exportSession,
  };
}
