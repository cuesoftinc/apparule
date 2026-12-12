"use client";

// Models controllers (R24): discovery with search, one portfolio profile, the
// signed-in model's own editor, and the tag picker of the create-look flow.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import type {
  ModelProfile,
  ModelProfileWrite,
  ModelSummary,
  MyModelProfile,
  PortfolioItem,
  PortfolioWrite,
} from "@/models/entities/modelling";
import { MAX_MODEL_TAGS } from "@/models/entities/modelling";
import type { Post } from "@/models/entities/post";
import { modelsRepo } from "@/models/repositories/models-repo";
import { useLoad } from "./use-load";
import { usePagedLoad } from "./use-paged-load";
import { N_ } from "@/i18n/marker";
import { tNow } from "@/i18n/marker";

/** Discovery: the grid, narrowed by a search typed in the field. */
export function useModels(q: string) {
  const term = q.trim();
  const { state, reload, more } = usePagedLoad<ModelSummary>(
    (cursor) => modelsRepo.list(cursor ? { q: term, cursor } : { q: term }),
    term,
    (model) => model.person.username,
  );
  return { state, reload, more };
}

/** One model's portfolio profile. */
export function useModelProfile(username: string | null) {
  const { state, reload } = useLoad<ModelProfile | null>(
    async () => (username ? modelsRepo.get(username) : null),
    username ?? "",
  );
  return { state, reload };
}

/** The looks a model is tagged in. */
export function useTaggedLooks(username: string | null) {
  const { state, reload, more } = usePagedLoad<Post>(
    async (cursor) =>
      username
        ? cursor
          ? modelsRepo.taggedPosts(username, cursor)
          : modelsRepo.taggedPosts(username)
        : { items: [], next_cursor: null },
    username ?? "",
  );
  return { state, reload, more };
}

export interface ModelEditorFailure {
  field: "height_cm" | "headline" | null;
  message: string;
}

/** The signed-in model's own profile: save, add and remove portfolio items. */
export function useMyModelProfile() {
  const { state, update, reload } = useLoad<MyModelProfile>(modelsRepo.mine);
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<ModelEditorFailure | null>(null);

  const save = useCallback(
    async (body: ModelProfileWrite) => {
      setBusy(true);
      setFailure(null);
      try {
        const saved = await modelsRepo.save(body);
        update(() => saved);
        return true;
      } catch (error) {
        const field = error instanceof ApiError ? error.details?.field : null;
        setFailure({
          field: field === "height_cm" || field === "headline" ? field : null,
          message:
            error instanceof ApiError && error.status === 422
              ? error.message
              : tNow("Couldn't save your profile"),
        });
        return false;
      } finally {
        setBusy(false);
      }
    },
    [update],
  );

  const addItem = useCallback(
    async (body: PortfolioWrite) => {
      try {
        const item = await modelsRepo.addPortfolio(body);
        update((p) => ({ ...p, portfolio: [item, ...p.portfolio] }));
        return true;
      } catch {
        setFailure({
          field: null,
          message: N_("Couldn't add that to your portfolio"),
        });
        return false;
      }
    },
    [update],
  );

  const removeItem = useCallback(
    async (item: PortfolioItem) => {
      update((p) => ({
        ...p,
        portfolio: p.portfolio.filter((x) => x.id !== item.id),
      }));
      try {
        await modelsRepo.removePortfolio(item.id);
      } catch {
        update((p) => ({ ...p, portfolio: [item, ...p.portfolio] }));
        setFailure({ field: null, message: N_("Couldn't remove that item") });
      }
    },
    [update],
  );

  return {
    state,
    reload,
    busy,
    failure,
    clearFailure: () => setFailure(null),
    save,
    addItem,
    removeItem,
  };
}

/** The Tag Models step: search, pick up to five (from `initial`), then `picked` goes to the caller. */
export function useModelTagPicker(initial: ModelSummary[] = []) {
  const [query, setQuery] = useState("");
  const [picked, setPicked] = useState<ModelSummary[]>(initial);
  const [results, setResults] = useState<ModelSummary[]>([]);
  const [searching, setSearching] = useState(true);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let alive = true;
    const timer = setTimeout(
      () => {
        setSearching(true);
        modelsRepo.list({ q: query.trim() }).then(
          (page) => {
            if (!alive) return;
            setResults(page.items);
            setFailed(false);
            setSearching(false);
          },
          () => {
            if (!alive) return;
            setFailed(true);
            setSearching(false);
          },
        );
      },
      query === "" ? 0 : 150,
    );
    return () => {
      alive = false;
      clearTimeout(timer);
    };
  }, [query]);

  const isPicked = (username: string) =>
    picked.some((m) => m.person.username === username);

  const toggle = useCallback((model: ModelSummary) => {
    setPicked((current) =>
      current.some((m) => m.person.username === model.person.username)
        ? current.filter((m) => m.person.username !== model.person.username)
        : current.length >= MAX_MODEL_TAGS
          ? current
          : [...current, model],
    );
  }, []);

  const remove = useCallback(
    (username: string) =>
      setPicked((current) =>
        current.filter((m) => m.person.username !== username),
      ),
    [],
  );

  return {
    query,
    setQuery,
    picked,
    results,
    searching,
    failed,
    isPicked,
    full: picked.length >= MAX_MODEL_TAGS,
    toggle,
    remove,
  };
}
