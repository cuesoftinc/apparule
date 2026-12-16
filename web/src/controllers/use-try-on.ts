"use client";

// Try On controller: reads the look and the post, fits the garment to the
// shopper's body, and keeps the picked fabric and colour (saved when they are
// the designer's own). The garment still being made is read again every 5 s
// for up to GARMENT_WAIT_MS; then the screen says it is late and offers Check
// Again, which reads it afresh.
import { useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { OrderChoice, Post, TryOnLook } from "@/models";
import { ApiError } from "@/lib/api";
import {
  colourOptions,
  fabricOptions,
  garmentLookFor,
  type ColourOption,
  type FabricOption,
} from "@/lib/try-on-options";
import { postsRepo } from "@/models/repositories/posts-repo";
import { tryOnRepo } from "@/models/repositories/try-on-repo";
import { runFit } from "./try-on-fit";
import { stateForLook, type TryOnState } from "./try-on-state";

export const PENDING_POLL_MS = 5_000;
/** How long a garment still being made is read again before the screen offers Check Again. */
export const GARMENT_WAIT_MS = 5 * 60_000;
const NO_GARMENT_COLOUR = "#cccccc";

interface Loaded {
  look: TryOnLook;
  post: Post;
}

export function useTryOn(postId: string) {
  const [attempt, setAttempt] = useState(0);
  const [state, setState] = useState<TryOnState>({ kind: "loading" });
  const [loaded, setLoaded] = useState<Loaded | null>(null);
  const [fabricId, setFabricId] = useState<string | null>(null);
  const [colourId, setColourId] = useState<string | null>(null);
  const saveTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    const abort = new AbortController();
    let timer: ReturnType<typeof setTimeout> | null = null;
    const waitUntil = Date.now() + GARMENT_WAIT_MS;
    const fail = (error: unknown) => {
      if (abort.signal.aborted) return;
      if (
        error instanceof ApiError &&
        (error.status === 404 || error.status === 403)
      ) {
        setState({ kind: "not_found" });
      } else {
        setState({ kind: "error", offline: !(error instanceof ApiError) });
      }
    };
    const fitNow = (look: TryOnLook) => {
      setState({ kind: "fitting" });
      void runFit(() => tryOnRepo.fit(postId), { signal: abort.signal }).then(
        (outcome) => {
          if (outcome.kind === "cancelled") return;
          if (outcome.kind === "ready") {
            setState({ kind: "ready", glbUrl: outcome.glbUrl });
          } else if (outcome.kind === "no_measurements") {
            setState({ kind: "no_measurements" });
          } else if (outcome.kind === "unavailable") {
            setState(stateForUnavailable(look));
          } else if (outcome.kind === "timeout") {
            setState({ kind: "fit_failed", reason: "timeout" });
          } else {
            setState({ kind: "fit_failed", reason: "error" });
          }
        },
      );
    };
    const read = (first: boolean) =>
      Promise.all([
        tryOnRepo.look(postId),
        first ? postsRepo.get(postId) : null,
      ]).then(([look, post]) => {
        if (abort.signal.aborted) return;
        setLoaded((prev) => {
          const nextPost = post ?? prev?.post;
          return nextPost ? { look, post: nextPost } : prev;
        });
        const next = stateForLook(look);
        if (next.kind === "fitting") fitNow(look);
        else if (
          next.kind === "garment_pending" &&
          Date.now() + PENDING_POLL_MS > waitUntil
        ) {
          setState({ kind: "garment_late" });
        } else {
          setState(next);
          if (next.kind === "garment_pending") {
            timer = setTimeout(
              () => void read(false).catch(fail),
              PENDING_POLL_MS,
            );
          }
        }
      });
    void read(true).catch(fail);
    return () => {
      abort.abort();
      if (timer) clearTimeout(timer);
    };
  }, [postId, attempt]);

  const look = loaded?.look ?? null;
  const garment = look?.garment_3d ?? null;
  const fabrics = useMemo<FabricOption[]>(
    () => (look ? fabricOptions(look) : []),
    [look],
  );
  const colours = useMemo<ColourOption[]>(
    () =>
      look
        ? colourOptions(look, garment ?? { base_colour: NO_GARMENT_COLOUR })
        : [],
    [look, garment],
  );
  const fabric =
    fabrics.find((f) => f.id === (fabricId ?? look?.choice?.fabric_id)) ??
    fabrics[0] ??
    null;
  const colour =
    colours.find((c) => c.id === (colourId ?? look?.choice?.colour_id)) ??
    colours[0] ??
    null;

  const queueSave = useCallback(
    (next: { fabric: FabricOption | null; colour: ColourOption | null }) => {
      if (saveTimer.current) clearTimeout(saveTimer.current);
      saveTimer.current = setTimeout(() => {
        void tryOnRepo
          .saveChoice(postId, {
            fabric_id: next.fabric?.fromLook ? next.fabric.id : null,
            colour_id: next.colour?.fromLook ? next.colour.id : null,
          })
          .catch(() => undefined);
      }, 400);
    },
    [postId],
  );
  useEffect(
    () => () => {
      if (saveTimer.current) clearTimeout(saveTimer.current);
    },
    [],
  );

  const pickFabric = (id: string) => {
    setFabricId(id);
    queueSave({ fabric: fabrics.find((f) => f.id === id) ?? null, colour });
  };
  const pickColour = (id: string) => {
    setColourId(id);
    queueSave({ fabric, colour: colours.find((c) => c.id === id) ?? null });
  };

  const savedChoice = {
    fabric_id: fabric?.fromLook ? fabric.id : null,
    colour_id: colour?.fromLook ? colour.id : null,
  };
  const garmentLook = fabric && colour ? garmentLookFor(fabric, colour) : null;
  const orderChoice: OrderChoice = {
    // "As Pictured" is the item itself, not a fabric the shopper chose: orders do not record it
    fabric:
      fabric && fabric.surface
        ? { id: fabric.fromLook ? fabric.id : null, name: fabric.name }
        : null,
    colour: colour
      ? {
          id: colour.fromLook ? colour.id : null,
          name: colour.name,
          hex: colour.hex ?? garment?.base_colour ?? "#cccccc",
        }
      : null,
  };

  return {
    state,
    look,
    post: loaded?.post ?? null,
    fabrics,
    colours,
    fabric,
    colour,
    pickFabric,
    pickColour,
    garmentLook,
    orderChoice,
    savedChoice,
    retry: () => {
      setState({ kind: "loading" });
      setAttempt((n) => n + 1);
    },
  };
}

function stateForUnavailable(look: TryOnLook): TryOnState {
  return look.garment_3d?.status === "failed"
    ? { kind: "unavailable", reason: "failed" }
    : { kind: "unavailable", reason: "none" };
}
