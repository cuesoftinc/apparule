"use client";

// Client book controllers (R21): the list with its search and sort, one
// client with their measurements, and a client's own shares (R5).
import { useCallback, useEffect, useMemo, useState } from "react";
import type {
  Client,
  ClientDetail,
  ClientInput,
  ClientSort,
  MeasurementShare,
} from "@/models/entities/client-book";
import { clientsRepo } from "@/models/repositories/clients-repo";
import { uuid } from "@/lib/uuid";

const SEARCH_DELAY_MS = 250;

/**
 * The book for a search and a sort. Typing waits a beat before it asks; the
 * list is loading from the moment the question changes until its answer lands.
 */
export function useClientList() {
  const [query, setQuery] = useState("");
  const [sort, setSort] = useState<ClientSort>("name");
  const [asked, setAsked] = useState(query);
  const [answer, setAnswer] = useState<{
    key: string;
    items: Client[] | null;
  } | null>(null);
  const [nonce, setNonce] = useState(0);

  useEffect(() => {
    const timer = setTimeout(() => setAsked(query), SEARCH_DELAY_MS);
    return () => clearTimeout(timer);
  }, [query]);

  const key = `${asked}|${sort}|${nonce}`;
  useEffect(() => {
    let cancelled = false;
    clientsRepo.list(asked, sort).then(
      (page) => {
        if (!cancelled) setAnswer({ key, items: page.items });
      },
      () => {
        if (!cancelled) setAnswer({ key, items: null });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [asked, sort, key]);

  const settled = answer?.key === key;
  const reload = useCallback(() => setNonce((n) => n + 1), []);
  return {
    query,
    setQuery,
    sort,
    setSort,
    items: answer?.items ?? [],
    loading: answer === null,
    refreshing: !settled && answer !== null,
    error: settled && answer?.items === null,
    searching: asked.trim() !== "",
    reload,
  };
}

export function useClient(id: string) {
  const [state, setState] = useState<{
    detail: ClientDetail | null;
    error: boolean;
    loaded: boolean;
  }>({ detail: null, error: false, loaded: false });
  const [nonce, setNonce] = useState(0);

  useEffect(() => {
    let cancelled = false;
    clientsRepo.get(id).then(
      (detail) => {
        if (!cancelled) setState({ detail, error: false, loaded: true });
      },
      () => {
        if (!cancelled) setState({ detail: null, error: true, loaded: true });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [id, nonce]);

  const reload = useCallback(() => setNonce((n) => n + 1), []);
  const replace = useCallback(
    (detail: ClientDetail) => setState({ detail, error: false, loaded: true }),
    [],
  );

  const actions = useMemo(
    () => ({
      update: (patch: Partial<ClientInput>) =>
        clientsRepo.update(id, patch).then(replace),
      remove: () => clientsRepo.remove(id),
      addManual: async (measurements: { name: string; value_cm: number }[]) => {
        await clientsRepo.addManualSession(id, measurements, uuid());
        reload();
      },
      requestShare: (username: string) =>
        clientsRepo.requestShare(id, username).then(replace),
      stopShare: () => clientsRepo.stopShare(id).then(replace),
    }),
    [id, replace, reload],
  );

  return {
    detail: state.detail,
    loading: !state.loaded,
    error: state.error,
    reload,
    ...actions,
  };
}

/** The shares the caller has been asked for, gave, or stopped (R5). */
export function useMyShares() {
  const [state, setState] = useState<{
    items: MeasurementShare[];
    error: boolean;
    loaded: boolean;
  }>({ items: [], error: false, loaded: false });
  const [nonce, setNonce] = useState(0);

  useEffect(() => {
    let cancelled = false;
    clientsRepo.myShares().then(
      (page) => {
        if (!cancelled)
          setState({ items: page.items, error: false, loaded: true });
      },
      () => {
        if (!cancelled) setState({ items: [], error: true, loaded: true });
      },
    );
    return () => {
      cancelled = true;
    };
  }, [nonce]);

  const reload = useCallback(() => setNonce((n) => n + 1), []);
  return {
    shares: state.items,
    loading: !state.loaded,
    error: state.error,
    reload,
    accept: (id: string) => clientsRepo.acceptShare(id).then(reload),
    revoke: (id: string) => clientsRepo.revokeShare(id).then(reload),
    shareWith: (designer: string) =>
      clientsRepo.shareWith(designer).then(() => reload()),
  };
}
