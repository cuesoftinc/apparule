"use client";

// Press and buyer accounts and wholesale: one hook per screen.
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import type {
  Accreditation,
  BuyerProfile,
  BuyerWrite,
  Inquiry,
  PressProfile,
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

/** What a business role's save answers with when an account is under 18. */
export const isAgeRefusal = (error: unknown) =>
  error instanceof ApiError && error.code === "age_band";

/** A profile that is `null` when the role is off (the API answers 403). */
async function orNull<T>(read: () => Promise<T>): Promise<T | null> {
  try {
    return await read();
  } catch (error) {
    if (error instanceof ApiError && error.status === 403) return null;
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

export function useInquiries() {
  const { state, reload } = useLoad(
    async () => (await wholesaleRepo.inquiries()).items,
    "inquiries",
  );
  return { state, reload };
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
