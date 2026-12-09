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
import { modelsRepo, modelTagsRepo } from "@/models/repositories/models-repo";
import { useLoad } from "./use-load";

/** Discovery: the grid, narrowed by a search typed in the field. */
export function useModels(q: string) {
  const term = q.trim();
  const { state, reload } = useLoad<ModelSummary[]>(
    async () => (await modelsRepo.list({ q: term })).items,
    term,
  );
  return { state, reload };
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
  const { state, reload } = useLoad<Post[]>(
    async () =>
      username ? (await modelsRepo.taggedPosts(username)).items : [],
    username ?? "",
  );
  return { state, reload };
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
              : "Couldn't save your profile",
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
          message: "Couldn't add that to your portfolio",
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
        setFailure({ field: null, message: "Couldn't remove that item" });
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

/** The Tag Models step: search, pick up to five, save with PUT /posts/{id}/model-tags. */
export function useModelTagPicker(initial: string[] = []) {
  const [query, setQuery] = useState("");
  const [picked, setPicked] = useState<ModelSummary[]>([]);
  const [results, setResults] = useState<ModelSummary[]>([]);
  const [searching, setSearching] = useState(false);
  const [failed, setFailed] = useState(false);

  useEffect(() => {
    let alive = true;
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setSearching(true);
    const timer = setTimeout(() => {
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
    }, 150);
    return () => {
      alive = false;
      clearTimeout(timer);
    };
  }, [query]);

  // Starting names, resolved once the first results arrive.
  useEffect(() => {
    if (initial.length === 0) return;
    let alive = true;
    void Promise.all(
      initial.map((name) => modelsRepo.list({ q: name }).then((p) => p.items)),
    ).then((lists) => {
      if (!alive) return;
      const found = lists
        .flat()
        .filter((m) => initial.includes(m.person.username));
      setPicked((current) =>
        current.length > 0
          ? current
          : [...new Map(found.map((m) => [m.person.username, m])).values()],
      );
    });
    return () => {
      alive = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);

  const isPicked = (username: string) =>
    picked.some((m) => m.person.username === username);
  const full = picked.length >= MAX_MODEL_TAGS;

  const toggle = useCallback((model: ModelSummary) => {
    setPicked((current) => {
      if (current.some((m) => m.person.username === model.person.username)) {
        return current.filter(
          (m) => m.person.username !== model.person.username,
        );
      }
      return current.length >= MAX_MODEL_TAGS ? current : [...current, model];
    });
  }, []);

  const remove = useCallback(
    (username: string) =>
      setPicked((current) =>
        current.filter((m) => m.person.username !== username),
      ),
    [],
  );

  const save = useCallback(
    (postId: string) =>
      modelTagsRepo.set(
        postId,
        picked.map((m) => m.person.username),
      ),
    [picked],
  );

  return {
    query,
    setQuery,
    picked,
    results,
    searching,
    failed,
    isPicked,
    full,
    toggle,
    remove,
    save,
  };
}
