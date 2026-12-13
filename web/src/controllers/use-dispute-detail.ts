"use client";

// One disputed order as staff read it: the order with its snapshot, its thread,
// and support's message into the thread.
import { useCallback, useEffect, useState } from "react";
import type { CommissionRequest, ThreadMessage } from "@/models";
import { moderationRepo } from "@/models/repositories/moderation-repo";

export function useDisputeDetail(orderId: string | null) {
  const [order, setOrder] = useState<CommissionRequest | null>(null);
  const [messages, setMessages] = useState<ThreadMessage[]>([]);
  const [loading, setLoading] = useState(orderId !== null);
  const [error, setError] = useState(false);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    if (orderId === null) return;
    let live = true;
    Promise.all([
      moderationRepo.disputeOrder(orderId),
      moderationRepo.disputeMessages(orderId),
    ]).then(
      ([o, thread]) => {
        if (!live) return;
        setOrder(o);
        setMessages(thread.items);
        setError(false);
        setLoading(false);
      },
      () => {
        if (!live) return;
        setError(true);
        setLoading(false);
      },
    );
    return () => {
      live = false;
    };
  }, [orderId, attempt]);

  const retry = useCallback(() => {
    setLoading(true);
    setError(false);
    setAttempt((n) => n + 1);
  }, []);

  /** Posts support's message; it joins the thread at once. */
  const send = useCallback(
    async (body: string) => {
      if (orderId === null) return;
      const message = await moderationRepo.postDisputeMessage(orderId, body);
      setMessages((current) => [...current, message]);
    },
    [orderId],
  );

  return { order, messages, loading, error, retry, send };
}
