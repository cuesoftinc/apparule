"use client";

// One posting at a time for the story and Reel creators (ST6, RL4): upload,
// the gate's check, then the post itself. The job outlives its dialog, so
// "Done" can leave the screen while the file goes up. Cancel drops the job; a
// post that still lands afterwards is deleted.
import { useCallback, useRef, useState } from "react";
import { ApiError } from "@/lib/api";
import { GATE_REFUSALS, postsRepo } from "@/models/repositories/posts-repo";
import {
  isSafetyCheckUnavailable,
  uploadFailure,
} from "@/models/repositories/upload";

export type JobPhase =
  | "uploading"
  | "starting"
  | "checking"
  | "failed"
  | "refused"
  | "gone"
  | "done";

export interface PostJob {
  kind: "story" | "reel";
  phase: JobPhase;
  /** 0 to 1 while uploading. */
  fraction: number;
  /** The gate's sentence for a refusal, or the line of a failure. */
  message: string | null;
  /** A story limit rather than a closed door. */
  limitHit: boolean;
  /** The account is no longer a designer (403 designer_required). */
  designerRequired: boolean;
  appealToken: string | null;
  review: "idle" | "asking" | "sent" | "failed";
}

/** What a runner reports, and the undo it hands back for a late landing. */
export interface JobContext {
  progress: (fraction: number) => void;
  /** The safety check is starting after a quiet spell; the file goes again. */
  starting: () => void;
  checking: () => void;
}
export type JobRunner = (
  context: JobContext,
) => Promise<{ undo: () => Promise<void> }>;

function failure(kind: PostJob["kind"], error: unknown): PostJob {
  const base: PostJob = {
    kind,
    phase: "failed",
    fraction: 0,
    message: null,
    limitHit: false,
    designerRequired: false,
    appealToken: null,
    review: "idle",
  };
  if (error instanceof ApiError) {
    if ((GATE_REFUSALS as readonly string[]).includes(error.code)) {
      const token = error.details?.appeal_token;
      return {
        ...base,
        phase: "refused",
        message: error.message,
        appealToken: typeof token === "string" ? token : null,
      };
    }
    if (error.code === "uploads_paused") {
      // Paused after refusals: the sentence says when; trying again now cannot work.
      return { ...base, phase: "refused", message: error.message };
    }
    if (
      (error.status === 403 || error.status === 429) &&
      !isSafetyCheckUnavailable(error)
    ) {
      return {
        ...base,
        phase: "gone",
        limitHit: error.status === 429,
        designerRequired: error.details?.reason === "designer_required",
        message: error.message,
      };
    }
  }
  // Each upload failure says what it is; "offline" only when nothing reached us.
  const known = uploadFailure(error);
  if (known.kind !== "unknown") return { ...base, message: known.message };
  return error instanceof ApiError ? { ...base, message: error.message } : base;
}

export function usePostingJob({
  onDone,
}: {
  onDone: (kind: PostJob["kind"]) => void;
}) {
  const [job, setJob] = useState<PostJob | null>(null);
  const run = useRef(0);
  const last = useRef<{ kind: PostJob["kind"]; runner: JobRunner } | null>(
    null,
  );

  const start = useCallback(
    async (kind: PostJob["kind"], runner: JobRunner) => {
      const id = ++run.current;
      last.current = { kind, runner };
      const live = () => id === run.current;
      setJob({
        kind,
        phase: "uploading",
        fraction: 0,
        message: null,
        limitHit: false,
        designerRequired: false,
        appealToken: null,
        review: "idle",
      });
      try {
        const result = await runner({
          progress: (fraction) => {
            if (live()) {
              setJob((j) => (j ? { ...j, phase: "uploading", fraction } : j));
            }
          },
          starting: () => {
            if (live()) {
              setJob((j) => (j ? { ...j, phase: "starting" } : j));
            }
          },
          checking: () => {
            if (live()) {
              setJob((j) => (j ? { ...j, phase: "checking" } : j));
            }
          },
        });
        if (!live()) {
          await result.undo().catch(() => undefined);
          return;
        }
        setJob((j) => (j ? { ...j, phase: "done", fraction: 1 } : j));
        onDone(kind);
      } catch (error) {
        if (live()) setJob(failure(kind, error));
      }
    },
    [onDone],
  );

  const retry = useCallback(() => {
    if (last.current) void start(last.current.kind, last.current.runner);
  }, [start]);

  const cancel = useCallback(() => {
    run.current += 1;
    setJob(null);
  }, []);

  const askForReview = useCallback(async () => {
    const token = job?.appealToken;
    if (!token) return;
    const set = (review: PostJob["review"]) =>
      setJob((j) => (j ? { ...j, review } : j));
    set("asking");
    try {
      await postsRepo.askForReview(token);
      set("sent");
    } catch {
      set("failed");
    }
  }, [job?.appealToken]);

  return { job, start, retry, cancel, askForReview };
}
