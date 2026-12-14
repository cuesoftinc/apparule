"use client";

// Moderation controllers: the B7a staff queue (open reports, the audit trail
// and the actions), the user-side report and block calls (SOC-009) and the
// Under Review read of an owner's held post.
import { useCallback, useEffect, useRef, useState } from "react";
import type {
  BlockedAccount,
  ModerationAction,
  ModerationActionInput,
  Report,
  ReportReason,
  ReportSubjectKind,
  ReviewStatus,
} from "@/models";
import { ApiError } from "@/lib/api";
import { moderationRepo } from "@/models/repositories/moderation-repo";
import { announceBlockChange } from "./block-events";

/** User-side report submission (report post/comment/story, SOC-009). */
export function useReport() {
  const [submitting, setSubmitting] = useState(false);

  const fileReport = useCallback(
    async (
      subjectKind: ReportSubjectKind,
      subjectId: string,
      reason: ReportReason,
      detail?: string,
    ) => {
      setSubmitting(true);
      try {
        return await moderationRepo.fileReport(
          subjectKind,
          subjectId,
          reason,
          detail,
        );
      } finally {
        setSubmitting(false);
      }
    },
    [],
  );

  return { submitting, fileReport };
}

/**
 * Silent block of an account (data-model §6.2). [from] is the content the
 * block was made from, which the staff signal names (Apple 1.2). A block that
 * lands announces itself so every listing screen reloads (block-events).
 */
export function useBlock() {
  const [working, setWorking] = useState(false);

  const block = useCallback(
    async (account: string, from?: { kind: string; id: string } | null) => {
      setWorking(true);
      try {
        await moderationRepo.block(account, from);
        announceBlockChange({ username: account, blocked: true });
      } finally {
        setWorking(false);
      }
    },
    [],
  );

  return { working, block };
}

/** Every page of GET /blocks, in the order served. */
async function readAllBlocked(): Promise<BlockedAccount[]> {
  const rows: BlockedAccount[] = [];
  let cursor: string | undefined;
  do {
    const page = await moderationRepo.blocked(cursor);
    rows.push(...page.items);
    cursor = page.next_cursor ?? undefined;
  } while (cursor);
  return rows;
}

/**
 * The caller's blocked accounts (Settings, Privacy and Consent), every page
 * read, newest block first; unblock drops the row once the API answers.
 */
export function useBlockedAccounts() {
  const [accounts, setAccounts] = useState<BlockedAccount[]>([]);
  const accountsRef = useRef<BlockedAccount[]>([]);
  useEffect(() => {
    accountsRef.current = accounts;
  }, [accounts]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);

  const load = useCallback(
    () =>
      readAllBlocked().then(
        (rows) => {
          setAccounts(rows);
          setError(false);
          setLoading(false);
        },
        () => {
          setError(true);
          setLoading(false);
        },
      ),
    [],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    setError(false);
    return load();
  }, [load]);

  /** The row leaves at once; a failed unblock puts it back where it was. */
  const unblock = useCallback(async (username: string) => {
    const before = accountsRef.current;
    const index = before.findIndex((a) => a.account.username === username);
    const removed = before[index];
    setAccounts((prev) => prev.filter((a) => a.account.username !== username));
    try {
      await moderationRepo.unblock(username);
    } catch (error) {
      if (removed) {
        setAccounts((prev) =>
          prev.some((a) => a.account.username === username)
            ? prev
            : [...prev.slice(0, index), removed, ...prev.slice(index)],
        );
      }
      throw error;
    }
    announceBlockChange({ username, blocked: false });
  }, []);

  return { accounts, loading, error, reload, unblock };
}

/**
 * Whether the caller blocked this account, read once while [enabled]; a
 * profile the server hides is the caller's own block more often than a removal.
 */
export function useIsBlocked(username: string, enabled: boolean) {
  const [state, setState] = useState<{ username: string; blocked: boolean }>();
  useEffect(() => {
    if (!enabled) return;
    let live = true;
    void readAllBlocked().then(
      (rows) => {
        if (live)
          setState({
            username,
            blocked: rows.some((r) => r.account.username === username),
          });
      },
      () => undefined,
    );
    return () => {
      live = false;
    };
  }, [username, enabled]);
  const unblock = useCallback(async () => {
    await moderationRepo.unblock(username);
    setState({ username, blocked: false });
    announceBlockChange({ username, blocked: false });
  }, [username]);
  return {
    blocked: enabled && state?.username === username && state.blocked,
    unblock,
  };
}

export function useModeration() {
  const [reports, setReports] = useState<Report[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState<string | null>(null);
  const [forbidden, setForbidden] = useState(false);

  const load = useCallback(
    () =>
      moderationRepo.queue().then(
        (page) => {
          setReports(page.items);
          setError(null);
          setForbidden(false);
          setLoading(false);
        },
        (e: unknown) => {
          if (e instanceof ApiError && e.code === "forbidden") {
            setForbidden(true);
          } else {
            setError(e instanceof Error ? e.message : "Failed to load queue");
          }
          setLoading(false);
        },
      ),
    [],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    setError(null);
    setForbidden(false);
    return load();
  }, [load]);

  const act = useCallback(
    async (
      reportId: string,
      action: ModerationAction,
      input?: ModerationActionInput,
    ) => {
      const actioned = await moderationRepo.act(reportId, action, input);
      // The row stays in the list and moves to the answered side (the audit
      // trail keeps what moderation did, dismissals included).
      setReports((prev) => prev.map((r) => (r.id === reportId ? actioned : r)));
      return actioned;
    },
    [],
  );

  return { reports, loading, error, forbidden, reload, act };
}

/** Where an owner's held post stands (the Under Review screen). */
export function useReviewStatus(postId: string) {
  const [review, setReview] = useState<ReviewStatus | null>(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [forbidden, setForbidden] = useState(false);

  const load = useCallback(
    () =>
      moderationRepo.reviewStatus(postId).then(
        (value) => {
          setReview(value);
          setError(false);
          setForbidden(false);
          setLoading(false);
        },
        (e: unknown) => {
          if (
            e instanceof ApiError &&
            (e.code === "forbidden" || e.code === "not_found")
          ) {
            setForbidden(true);
          } else {
            setError(true);
          }
          setLoading(false);
        },
      ),
    [postId],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    setError(false);
    return load();
  }, [load]);

  return { review, loading, error, forbidden, reload };
}
