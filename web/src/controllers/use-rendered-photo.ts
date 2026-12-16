"use client";

// The photo-realistic picture's controller, shared by Try On (R59) and the
// Measure tab's portrait (R60): asks for the picture, keeps the previous one
// under the skeleton while a new one renders (a changed `key` settles for
// 600 ms first), and moves the state machine in try-on-photo-state.ts. Nothing
// is asked while the 3D tab is showing, or before `loaded`.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { PhotoConsent, RenderAnswer } from "@/models";
import { tryOnRepo } from "@/models/repositories/try-on-repo";
import {
  pictureOf,
  stateForOutcome,
  type PhotoState,
  type Picture,
} from "./try-on-photo-state";
import {
  runRender,
  type FailureKind,
  type RenderOptions,
} from "./try-on-render";

export const PICK_SETTLE_MS = 600;

export interface RenderedPhotoConfig {
  /** The server's picture and the key it was made for are known. */
  loaded: boolean;
  /** A picture the server already holds: shown at once, not asked for again. */
  prior: Picture | null;
  /** What the picture depends on; a change asks for a new one. */
  key: string;
  /** False while the 3D tab shows. */
  active: boolean;
  render: (signal: AbortSignal) => Promise<RenderAnswer>;
  remove: () => Promise<void>;
  /** How the server reads this picture once it failed (a read, never a new ask); null while it has not. */
  failed?: () => Promise<FailureKind | null>;
  /** The server holds a failed picture for this key: shown as failed, not asked again by itself. */
  priorFailed?: FailureKind | null;
  /**
   * The stored photo consent, where a picture is only ever made from the
   * person's photo (the portrait): never asked shows the question and declined
   * shows nothing, without asking the server (which would answer 409
   * consent_required). Left out where the server falls back to the body.
   */
  consent?: PhotoConsent | null;
  options?: RenderOptions;
}

export function useRenderedPhoto(config: RenderedPhotoConfig) {
  const { loaded, prior, key, active } = config;
  const [state, setStateRaw] = useState<PhotoState>({ kind: "idle" });
  const [nonce, setNonce] = useState(0);
  const stateRef = useRef(state);
  const requested = useRef<{ key: string; nonce: number } | null>(null);
  const wasActive = useRef(false);
  const declined = useRef(false);
  // The answer given on this screen, which outranks the one read at load.
  const answered = useRef<PhotoConsent | null>(null);
  const abort = useRef<AbortController | null>(null);
  const configRef = useRef(config);
  const priorRef = useRef<Picture | null>(null);
  const priorKey = useRef("");
  useEffect(() => {
    configRef.current = config;
  });

  const commit = useCallback((next: PhotoState) => {
    stateRef.current = next;
    setStateRaw(next);
  }, []);

  useEffect(() => {
    priorRef.current = prior;
    priorKey.current = key;
    // eslint-disable-next-line react-hooks/exhaustive-deps -- the key when the picture arrived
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
    if (!requested.current && configRef.current.priorFailed) {
      requested.current = { key, nonce };
      commit(
        configRef.current.priorFailed === "unavailable"
          ? { kind: "unavailable" }
          : { kind: "failed", reason: "error", offline: false },
      );
      return;
    }
    const done = requested.current;
    if (done && done.key === key && done.nonce === nonce) return;
    // Only a screen that passes the consent is gated by it (Try On falls back to the body).
    const consent =
      configRef.current.consent === undefined
        ? null
        : (answered.current ?? configRef.current.consent);
    if (consent === "unasked" || consent === "declined") {
      requested.current = { key, nonce };
      commit(consent === "unasked" ? { kind: "consent" } : { kind: "off" });
      return;
    }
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
        () => configRef.current.render(controller.signal),
        configRef.current.failed,
        {
          ...configRef.current.options,
          signal: controller.signal,
        },
      ).then((outcome) => {
        const next = stateForOutcome(outcome, previous, declined.current);
        if (next && abort.current === controller) commit(next);
      });
    }, settle);
    return () => clearTimeout(timer);
  }, [loaded, active, key, nonce, commit]);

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
      answered.current = "allowed";
      retry();
    } catch {
      commit({ kind: "failed", reason: "error", offline: false });
    }
  }, [commit, retry]);

  const decline = useCallback(async () => {
    declined.current = true;
    answered.current = "declined";
    await tryOnRepo.setConsent(false).catch(() => undefined);
    retry();
  }, [retry]);

  const remove = useCallback(async () => {
    abort.current?.abort();
    try {
      await configRef.current.remove();
      commit({ kind: "deleted" });
    } catch {
      commit({ kind: "failed", reason: "error", offline: false });
    }
  }, [commit]);

  const shown = useMemo<PhotoState>(
    () =>
      state.kind === "idle" && prior
        ? { kind: "ready", picture: prior }
        : state,
    [state, prior],
  );
  return { state: shown, retry, allow, decline, remove };
}
