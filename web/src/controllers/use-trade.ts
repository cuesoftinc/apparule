"use client";

// Press and buyer accounts and wholesale: one hook per screen.
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import type {
  Accreditation,
  BuyerProfile,
  BuyerWrite,
  Inquiry,
  KitFileKind,
  PressKit,
  PressKitWrite,
  PressProfile,
  PressReplay,
  PressWrite,
  WholesaleQuote,
  WholesaleTerms,
} from "@/models/entities/trade";
import {
  buyerRepo,
  pressRepo,
  wholesaleRepo,
} from "@/models/repositories/trade-repo";
import { useLoad } from "./use-load";
import { usePagedLoad } from "./use-paged-load";
import { useSafetyCheckLine } from "./use-safety-check-line";

/** What a business role's save answers with when an account is under 18. */
export const isAgeRefusal = (error: unknown) =>
  error instanceof ApiError && error.code === "age_band";

/** A profile that is `null` when the role is off (the API answers 403). */
async function orNull<T>(
  read: () => Promise<T>,
  statuses: number[] = [403],
): Promise<T | null> {
  try {
    return await read();
  } catch (error) {
    if (error instanceof ApiError && statuses.includes(error.status)) {
      return null;
    }
    throw error;
  }
}

function useSaver() {
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState<"age" | "failed" | null>(null);
  const run = useCallback(async <T>(action: () => Promise<T>) => {
    setBusy(true);
    setFailure(null);
    try {
      return await action();
    } catch (error) {
      setFailure(isAgeRefusal(error) ? "age" : "failed");
      return null;
    } finally {
      setBusy(false);
    }
  }, []);
  return { busy, failure, run };
}

export function usePress() {
  const { state, update, reload } = useLoad(
    () => orNull(pressRepo.mine),
    "press",
  );
  const passes = useLoad(() => orNull(pressRepo.accreditations), "passes");
  const saver = useSaver();
  const profile: PressProfile | null =
    state.status === "ready" ? state.data : null;
  return {
    state,
    reload,
    profile,
    passes: (passes.state.status === "ready" && passes.state.data
      ? passes.state.data.items
      : []) as Accreditation[],
    busy: saver.busy,
    failure: saver.failure,
    save: async (body: PressWrite) => {
      const saved = await saver.run(() => pressRepo.save(body));
      if (saved) update(() => saved);
      return saved !== null;
    },
    requestVerification: async (evidence_url: string, note: string) => {
      const saved = await saver.run(() =>
        pressRepo.requestVerification({ evidence_url, note }),
      );
      if (saved) update(() => saved);
      return saved !== null;
    },
    leave: async () => {
      const done = await saver.run(() => pressRepo.leave());
      if (done !== null) update(() => null);
      return done !== null;
    },
  };
}

export function useBuyer() {
  const { state, update, reload } = useLoad(
    () => orNull(buyerRepo.mine),
    "buyer",
  );
  const saver = useSaver();
  const profile: BuyerProfile | null =
    state.status === "ready" ? state.data : null;
  return {
    state,
    reload,
    profile,
    busy: saver.busy,
    failure: saver.failure,
    save: async (body: BuyerWrite) => {
      const saved = await saver.run(() => buyerRepo.save(body));
      if (saved) update(() => saved);
      return saved !== null;
    },
    requestVerification: async (evidence_url: string, note: string) => {
      const saved = await saver.run(() =>
        buyerRepo.requestVerification({ evidence_url, note }),
      );
      if (saved) update(() => saved);
      return saved !== null;
    },
    leave: async () => {
      const done = await saver.run(() => buyerRepo.leave());
      if (done !== null) update(() => null);
      return done !== null;
    },
  };
}

export function useWholesaleSettings() {
  const { state, update, reload } = useLoad(
    async () => (await wholesaleRepo.mine()).terms,
    "wholesale",
  );
  const saver = useSaver();
  return {
    state,
    reload,
    busy: saver.busy,
    failure: saver.failure,
    save: async (terms: WholesaleTerms) => {
      const saved = await saver.run(() => wholesaleRepo.save(terms));
      if (saved) update(() => saved);
      return saved !== null;
    },
  };
}

/** The designer's own looks with their wholesale price (the phone app's Your Looks). */
export function useWholesaleLooks() {
  const { state, reload } = useLoad(
    async () => (await wholesaleRepo.mine()).looks ?? [],
    "wholesale-looks",
  );
  const saver = useSaver();
  return {
    state,
    reload,
    busy: saver.busy,
    failure: saver.failure,
    save: async (
      postId: string,
      body: { price_minor: number; currency: string; min_units: number },
    ) => {
      const done = await saver.run(() => wholesaleRepo.saveLook(postId, body));
      if (done !== null) reload();
      return done !== null;
    },
    remove: async (postId: string) => {
      const done = await saver.run(() => wholesaleRepo.removeLook(postId));
      if (done !== null) reload();
      return done !== null;
    },
  };
}

export function useInquiries() {
  const { state, reload, more } = usePagedLoad<Inquiry>(
    (cursor) =>
      cursor ? wholesaleRepo.inquiries(cursor) : wholesaleRepo.inquiries(),
    "inquiries",
  );
  return { state, reload, more };
}

export function useInquiry(id: string) {
  const { state, reload } = useLoad(
    () => wholesaleRepo.inquiry(id),
    `inq-${id}`,
  );
  const saver = useSaver();
  return {
    state,
    reload,
    busy: saver.busy,
    failure: saver.failure,
    reply: async (body: string, quote?: WholesaleQuote) => {
      const done = await saver.run(() => wholesaleRepo.reply(id, body, quote));
      if (done !== null) reload();
      return done !== null;
    },
    close: async () => {
      const done = await saver.run(() => wholesaleRepo.close(id));
      if (done) reload();
      return done !== null;
    },
  };
}

export type { Inquiry };

/** One event's press side: the host reads and answers passes, a press account asks for one. */
export function useEventPress(eventId: string) {
  // Only the host reads the list; anyone else is answered 404 and asks for a pass.
  const list = useLoad(
    () => orNull(() => pressRepo.eventAccreditations(eventId), [403, 404]),
    `event-press-${eventId}`,
  );
  const saver = useSaver();
  const items: Accreditation[] =
    list.state.status === "ready" && list.state.data
      ? list.state.data.items
      : [];
  return {
    state: list.state,
    reload: list.reload,
    isHost: list.state.status === "ready" && list.state.data !== null,
    items,
    busy: saver.busy,
    failure: saver.failure,
    request: async (note: string) => {
      const done = await saver.run(() =>
        pressRepo.requestAccreditation(eventId, note),
      );
      if (done) list.reload();
      return done !== null;
    },
    decide: async (id: string, approve: boolean) => {
      const done = await saver.run(() => pressRepo.decide(id, approve));
      if (done) list.reload();
      return done !== null;
    },
  };
}

/** The signed-in designer's press kit: text, contacts and approved pictures. */
/** Whose press kit: the signed-in designer's own, another designer's, or an event's. */
export type PressKitTarget =
  | { kind: "me" }
  | { kind: "designer"; username: string }
  | { kind: "event"; id: string };

const kitKey = (target: PressKitTarget) =>
  target.kind === "me"
    ? "press-kit"
    : `press-kit-${target.kind}-${target.kind === "designer" ? target.username : target.id}`;

export function usePressKit(target: PressKitTarget = { kind: "me" }) {
  const { state, reload } = useLoad(() => {
    if (target.kind === "designer")
      return pressRepo.designerKit(target.username);
    if (target.kind === "event") return pressRepo.eventKit(target.id);
    return pressRepo.myKit();
  }, kitKey(target));
  const saver = useSaver();
  const safety = useSafetyCheckLine();
  const kit: PressKit | null = state.status === "ready" ? state.data : null;
  return {
    state,
    safetyStarting: safety.starting,
    reload,
    kit,
    busy: saver.busy,
    failure: saver.failure,
    save: async (body: PressKitWrite) => {
      const saved = await saver.run(() =>
        target.kind === "event"
          ? pressRepo.saveEventKit(target.id, body)
          : pressRepo.saveKit(body),
      );
      if (saved) reload();
      return saved !== null;
    },
    /** `draft` is the form as it stands: a kit not saved yet is saved from it first. */
    addImage: async (
      file: File,
      caption: string,
      kind: KitFileKind = "photo",
      draft?: PressKitWrite,
    ) => {
      const done = await saver
        .run(async () => {
          let kitId = kit?.id;
          if (!kitId) {
            if (!draft) throw new Error("kit_not_saved");
            const first =
              target.kind === "event"
                ? await pressRepo.saveEventKit(target.id, draft)
                : await pressRepo.saveKit(draft);
            kitId = first.id;
            if (!kitId) throw new Error("kit_not_saved");
          }
          const media = await pressRepo.uploadPicture(file, safety.onStarting);
          return pressRepo.addKitImage(kitId, media.id, caption, kind);
        })
        .finally(safety.clear);
      if (done) reload();
      return done !== null;
    },
    removeImage: async (imageId: string) => {
      if (!kit?.id) return false;
      const kitId = kit.id;
      const done = await saver.run(() =>
        pressRepo.removeKitImage(kitId, imageId),
      );
      if (done !== null) reload();
      return done !== null;
    },
  };
}

/** A designer's wholesale collection, and starting an inquiry with them. */
export function useCollection(username: string) {
  const { state, reload } = useLoad(
    () => wholesaleRepo.collection(username),
    `collection-${username}`,
  );
  const saver = useSaver();
  return {
    state,
    reload,
    busy: saver.busy,
    failure: saver.failure,
    start: (subject: string, message: string) =>
      saver.run(() => wholesaleRepo.start(username, { subject, message })),
  };
}

/** Where the signed-in press account stands for a ticketed live stream, and the request for access. */
export function usePressAccess(liveId: string) {
  const { state, reload } = useLoad(
    () => pressRepo.liveAccess(liveId),
    `press-access-${liveId}`,
  );
  const saver = useSaver();
  return {
    state,
    reload,
    busy: saver.busy,
    failure: saver.failure,
    request: async (eventId: string, note: string) => {
      const done = await saver.run(() =>
        pressRepo.requestAccreditation(eventId, note),
      );
      if (done) reload();
      return done !== null;
    },
  };
}

/** An outlet's public press page (GET /press/{username}). */
export function usePressPublicProfile(username: string) {
  const { state, reload } = useLoad(
    () => pressRepo.publicProfile(username),
    `press-public-${username}`,
  );
  return { state, reload };
}

/** Replays held for verified press. */
export function usePressReplays() {
  const { state, reload, more } = usePagedLoad<PressReplay>(
    (cursor) => (cursor ? pressRepo.replays(cursor) : pressRepo.replays()),
    "press-replays",
  );
  return { state, reload, more };
}
