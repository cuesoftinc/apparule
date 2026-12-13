"use client";

// The client's page behind the link of their copy: read it, and stop copies.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import type { ClientCopy } from "@/models/entities/client-book";
import { clientsRepo } from "@/models/repositories/clients-repo";
import { tNow } from "@/i18n/marker";

export type ClientCopyPageState =
  | { kind: "loading" }
  | { kind: "ready"; copy: ClientCopy }
  | { kind: "invalid" }
  | { kind: "failed" };

export function useClientCopy(token: string) {
  const [page, setPage] = useState<ClientCopyPageState>({ kind: "loading" });
  const [stopping, setStopping] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const read = useCallback(
    (): Promise<ClientCopyPageState> =>
      token
        ? clientsRepo.copyLink(token).then(
            (copy): ClientCopyPageState => ({ kind: "ready", copy }),
            (e): ClientCopyPageState =>
              e instanceof ApiError && e.status === 404
                ? { kind: "invalid" }
                : { kind: "failed" },
          )
        : Promise.resolve({ kind: "invalid" }),
    [token],
  );

  useEffect(() => {
    let live = true;
    void read().then((next) => {
      if (live) setPage(next);
    });
    return () => {
      live = false;
    };
  }, [read]);

  const reload = useCallback(async () => {
    setPage({ kind: "loading" });
    setPage(await read());
  }, [read]);

  const stop = useCallback(async () => {
    setStopping(true);
    setError(null);
    try {
      setPage({ kind: "ready", copy: await clientsRepo.stopCopies(token) });
    } catch {
      setError(tNow("Couldn’t stop copies — try again."));
    } finally {
      setStopping(false);
    }
  }, [token]);

  return { page, stopping, error, stop, reload };
}
