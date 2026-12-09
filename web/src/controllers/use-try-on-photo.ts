"use client";

// Photo tab controller (R59): asks for the picture of the shopper wearing the
// look, keeps the previous one under the skeleton while a new fabric or colour
// renders (picks settle for 600 ms first), and moves the state machine in
// try-on-photo-state.ts. Nothing is asked while the 3D tab is showing.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { TryOnLook } from "@/models";
import { tryOnRepo } from "@/models/repositories/try-on-repo";
import {
  pictureOf,
  stateForOutcome,
  type PhotoState,
  type Picture,
} from "./try-on-photo-state";
import { runRender, type RenderOptions } from "./try-on-render";

export const PICK_SETTLE_MS = 600;

export interface PhotoChoice {
  fabric_id: string | null;
  colour_id: string | null;
}

const keyOf = (c: PhotoChoice) => `${c.fabric_id ?? ""}|${c.colour_id ?? ""}`;

export function useTryOnPhoto(
  postId: string,
  look: TryOnLook | null,
  choice: PhotoChoice,
  active: boolean,
  options: RenderOptions = {},
) {
  const [state, setStateRaw] = useState<PhotoState>({ kind: "idle" });
  const [nonce, setNonce] = useState(0);
  const stateRef = useRef(state);
  const requested = useRef<{ key: string; nonce: number } | null>(null);
  const wasActive = useRef(false);
  const declined = useRef(false);
  const abort = useRef<AbortController | null>(null);
  const optionsRef = useRef(options);
  const choiceRef = useRef(choice);
  const priorRef = useRef<Picture | null>(null);
  const priorKey = useRef("");
  useEffect(() => {
    optionsRef.current = options;
    choiceRef.current = choice;
  });

  const commit = useCallback((next: PhotoState) => {
    stateRef.current = next;
    setStateRaw(next);
  }, []);

  const key = keyOf(choice);
  const loaded = look !== null;

  // A picture the server already holds shows at once and is not asked for again.
  const prior = useMemo<Picture | null>(() => {
    const held = look?.render;
    return held?.status === "ready" && held.image_url
      ? { imageUrl: held.image_url, personKind: held.person_kind }
      : null;
  }, [look]);
  useEffect(() => {
    priorRef.current = prior;
    priorKey.current = keyOf(choiceRef.current);
  }, [prior]);

  useEffect(() => {
    if (!loaded || !active) {
      wasActive.current = false;
      return;
    }
    if (stateRef.current.kind === "off") return;
    if (!requested.current && priorRef.current && priorKey.current === key) {
      requested.current = { key, nonce };
      return;
    }
    const done = requested.current;
    if (done && done.key === key && done.nonce === nonce) return;
    const settle =
      wasActive.current && done && done.nonce === nonce ? PICK_SETTLE_MS : 0;
    wasActive.current = true;
    const timer = setTimeout(() => {
      abort.current?.abort();
      const controller = new AbortController();
      abort.current = controller;
      requested.current = { key, nonce };
      const previous = pictureOf(stateRef.current) ?? priorRef.current;
      commit({ kind: "rendering", previous });
      void runRender(
        () => tryOnRepo.render(postId, choiceRef.current, controller.signal),
        { ...optionsRef.current, signal: controller.signal },
      ).then((outcome) => {
        const next = stateForOutcome(outcome, previous, declined.current);
        if (next && abort.current === controller) commit(next);
      });
    }, settle);
    return () => clearTimeout(timer);
  }, [loaded, active, key, nonce, postId, commit]);

  useEffect(
    () => () => {
      abort.current?.abort();
    },
    [],
  );

  const retry = useCallback(() => setNonce((n) => n + 1), []);

  const allow = useCallback(async () => {
    try {
      await tryOnRepo.setConsent(true);
      retry();
    } catch {
      commit({ kind: "failed", reason: "error", offline: false });
    }
  }, [commit, retry]);

  const decline = useCallback(async () => {
    declined.current = true;
    await tryOnRepo.setConsent(false).catch(() => undefined);
    retry();
  }, [retry]);

  const remove = useCallback(async () => {
    abort.current?.abort();
    try {
      await tryOnRepo.deleteRender(postId);
      commit({ kind: "deleted" });
    } catch {
      commit({ kind: "failed", reason: "error", offline: false });
    }
  }, [postId, commit]);

  const shown: PhotoState =
    state.kind === "idle" && prior ? { kind: "ready", picture: prior } : state;
  return { state: shown, retry, allow, decline, remove };
}
