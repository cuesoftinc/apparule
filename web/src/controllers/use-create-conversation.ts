"use client";

// Starting a chat or a group (DM5, DM6) and adding people to one (DM8):
// working, failed (retry), or limited (the rule that only people you follow
// can be added, 409 messaging_unavailable).
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import type { Conversation, MessageCreate } from "@/models";
import { messagesRepo } from "@/models/repositories/messages-repo";
import { profilesRepo } from "@/models/repositories/profiles-repo";

export type CreateStatus = "idle" | "working" | "failed" | "limited";

export const GROUP_LIMIT = 32;

export function useCreateConversation() {
  const [status, setStatus] = useState<CreateStatus>("idle");

  const run = useCallback(
    async <T>(task: () => Promise<T>): Promise<T | null> => {
      setStatus("working");
      try {
        const out = await task();
        setStatus("idle");
        return out;
      } catch (e) {
        setStatus(
          e instanceof ApiError &&
            (e.code === "messaging_unavailable" || e.code === "forbidden")
            ? "limited"
            : "failed",
        );
        return null;
      }
    },
    [],
  );

  const create = useCallback(
    (
      members: string[],
      title?: string,
      message?: MessageCreate,
    ): Promise<Conversation | null> =>
      run(() =>
        messagesRepo.create({
          members,
          ...(title && members.length > 1 ? { title } : {}),
          ...(message ? { message } : {}),
        }),
      ),
    [run],
  );

  /** The direct chat with the person behind a username (their profile names the account id the API takes). */
  const openWith = useCallback(
    (username: string, message?: MessageCreate): Promise<Conversation | null> =>
      run(async () => {
        const profile = await profilesRepo.get(username);
        const member =
          profile.kind === "designer"
            ? profile.designer.account_id
            : (profile.account.id ?? username);
        return messagesRepo.create({
          members: [member],
          ...(message ? { message } : {}),
        });
      }),
    [run],
  );

  const addTo = useCallback(
    (conversationId: string, members: string[]): Promise<Conversation | null> =>
      run(() => messagesRepo.addMembers(conversationId, members)),
    [run],
  );

  const reset = useCallback(() => setStatus("idle"), []);

  return { status, create, openWith, addTo, reset };
}
