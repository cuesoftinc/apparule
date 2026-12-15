"use client";

// The story and Reel creators as one flow (pages.md D-1 ST4 to ST6, D-3 RL2 to
// RL4, D-7): capture, then edit (story) or details (Reel), then posting. The
// camera, the drafts and the posting job live here; the views render them.
import { useCallback, useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";
import { LIMITS, type CreatorKind, type Trim } from "@/lib/creator-limits";
import { clipFrames } from "@/lib/clip";
import { postsRepo } from "@/models/repositories/posts-repo";
import { reelsRepo } from "@/models/repositories/reels-repo";
import { storiesRepo } from "@/models/repositories/stories-repo";
import { warmUploadGate } from "@/models/repositories/upload";
import { announcePosted } from "./creator-events";
import { useCamera, type CapturedMedia } from "./use-creator-camera";
import { useOwnLooks, type OwnLook } from "./use-own-looks";
import { usePostingJob, type PostJob } from "./use-posting-job";
import { tNow } from "@/i18n/marker";

export type CreatorStage = "capture" | "edit" | "details" | "posting";
export type Audience = "followers" | "everyone";

export interface FlowPosition {
  kind: CreatorKind;
  stage: CreatorStage;
}

const FRAME_COUNT = 8;

export function useCreatorFlow({
  showToast,
}: {
  showToast: (input: { kind?: "success" | "error"; message: string }) => void;
}) {
  const { account } = useAuth();
  const router = useRouter();
  // Wake the safety check while the creator records; never waited for.
  useEffect(() => warmUploadGate(), []);
  const designer = account?.designer.enabled ?? false;
  const canEveryone = designer && account?.age_band !== "13_17";

  const [position, setPosition] = useState<FlowPosition | null>(null);
  const [media, setMedia] = useState<CapturedMedia | null>(null);
  const [limitNote, setLimitNote] = useState<string | null>(null);
  const [pickerOpen, setPickerOpen] = useState(false);
  const [postingOpen, setPostingOpen] = useState(false);
  const [editFailed, setEditFailed] = useState(false);
  const [jobMedia, setJobMedia] = useState<CapturedMedia | null>(null);

  // Story draft.
  const [text, setText] = useState("");
  const [audience, setAudience] = useState<Audience>("followers");
  const [look, setLook] = useState<OwnLook | null>(null);

  // Reel draft.
  const [trim, setTrim] = useState<Trim>({ startMs: 0, endMs: 0 });
  const [cover, setCover] = useState(0);
  const [uploadedCover, setUploadedCover] = useState<string | null>(null);
  const [caption, setCaption] = useState("");
  const [frames, setFrames] = useState<string[] | null>(null);
  const [checkFailed, setCheckFailed] = useState(false);

  const posting = usePostingJob({
    onDone: (kind) => {
      announcePosted(kind);
      showToast({
        kind: "success",
        message:
          kind === "story"
            ? tNow("Your story is live")
            : tNow("Your Reel is live"),
      });
      setPostingOpen(false);
      setPosition(null);
      setMedia(null);
    },
  });

  const kind = position?.kind ?? "story";
  const stage = position?.stage ?? "capture";
  const cameraOn =
    position?.stage === "capture" && (kind === "story" || designer);

  const camera = useCamera({
    enabled: cameraOn,
    session: position !== null,
    maxRecordMs: LIMITS[kind].maxMs,
    onRecorded: (recorded) => accept(recorded),
  });

  const looks = useOwnLooks(
    account?.username ?? null,
    designer && position !== null,
  );

  const reset = useCallback(() => {
    setMedia(null);
    setLimitNote(null);
    setText("");
    setAudience("followers");
    setLook(null);
    setTrim({ startMs: 0, endMs: 0 });
    setCover(0);
    setUploadedCover(null);
    setCaption("");
    setFrames(null);
    setCheckFailed(false);
    setEditFailed(false);
    setPickerOpen(false);
    setPostingOpen(false);
  }, []);

  const open = useCallback(
    (next: CreatorKind) => {
      reset();
      setPosition({ kind: next, stage: "capture" });
    },
    [reset],
  );

  const close = useCallback(() => {
    setPosition(null);
    reset();
  }, [reset]);

  const switchKind = useCallback((next: CreatorKind) => {
    setLimitNote(null);
    setPosition({ kind: next, stage: "capture" });
  }, []);

  /** A photo, a recorded clip or a gallery pick arrives. */
  function accept(picked: CapturedMedia) {
    setLimitNote(null);
    if (kind === "story") {
      if (picked.kind === "video" && picked.durationMs > LIMITS.story.maxMs) {
        setLimitNote("Story clips can be up to 15 seconds");
        return;
      }
      setMedia(picked);
      setEditFailed(false);
      setPosition({ kind: "story", stage: "edit" });
      return;
    }
    if (picked.kind === "photo") {
      setLimitNote("Reels are videos. Pick a clip or hold to record.");
      return;
    }
    if (picked.durationMs < LIMITS.reel.minMs) {
      setLimitNote("Hold for at least 3 seconds");
      return;
    }
    setMedia(picked);
    setTrim({
      startMs: 0,
      endMs: Math.min(picked.durationMs, LIMITS.reel.maxMs),
    });
    setCover(0);
    setUploadedCover(null);
    setFrames(null);
    setCheckFailed(false);
    setPosition({ kind: "reel", stage: "details" });
  }

  // The trim bar and the covers come from frames of the clip.
  useEffect(() => {
    if (position?.stage !== "details" || !media || frames !== null) return;
    let live = true;
    clipFrames(media.file, media.durationMs, FRAME_COUNT, 200).then((found) => {
      if (!live) return;
      setFrames(
        found.length > 0
          ? found
          : media.posterUrl
            ? Array.from({ length: FRAME_COUNT }, () => media.posterUrl)
            : [],
      );
    });
    return () => {
      live = false;
    };
  }, [position?.stage, media, frames]);

  const retryCapture = useCallback(() => {
    setMedia(null);
    setEditFailed(false);
    setPosition((p) => (p ? { kind: p.kind, stage: "capture" } : p));
  }, []);

  const uploadCover = useCallback((file: File) => {
    setUploadedCover(URL.createObjectURL(file));
    setCover(0);
  }, []);

  const startPost = useCallback(() => {
    if (!media || !position) return;
    setJobMedia(media);
    setCheckFailed(false);
    setPostingOpen(true);
    setPosition({ kind: position.kind, stage: "posting" });
    if (position.kind === "story") {
      void posting.start("story", async ({ progress, starting, checking }) => {
        const uploaded = await postsRepo.uploadMedia(media.file, {
          kind: "story",
          durationMs: media.durationMs,
          onProgress: progress,
          onSafetyCheckStarting: starting,
          onChecking: checking,
        });
        const story = await storiesRepo.create({
          media_id: uploaded.id,
          audience,
          text_overlay: text.trim() || undefined,
          look_post_id: look?.postId,
        });
        return { undo: () => storiesRepo.remove(story.id) };
      });
      return;
    }
    const keptMs = trim.endMs - trim.startMs;
    void posting.start("reel", async ({ progress, starting, checking }) => {
      const uploaded = await postsRepo.uploadMedia(media.file, {
        kind: "reel",
        durationMs: keptMs,
        onProgress: progress,
        onSafetyCheckStarting: starting,
        onChecking: checking,
      });
      const reel = await reelsRepo.create({
        media_id: uploaded.id,
        caption: caption.trim() || undefined,
        look_post_id: look?.postId,
        duration_ms: keptMs,
      });
      return { undo: () => postsRepo.remove(reel.id) };
    });
  }, [media, position, posting, audience, text, look, trim, caption]);

  // A posting that fails after its dialog was left says so.
  const { job } = posting;
  const reported = useRef<PostJob | null>(null);
  useEffect(() => {
    if (!job || postingOpen || reported.current === job) return;
    if (
      job.phase === "failed" ||
      job.phase === "refused" ||
      job.phase === "gone"
    ) {
      reported.current = job;
      showToast({
        kind: "error",
        message:
          job.kind === "story"
            ? tNow("Couldn’t post your story")
            : tNow("Couldn’t post your Reel"),
      });
    }
  }, [job, postingOpen, showToast]);

  const leavePosting = useCallback(() => {
    // Done: the screen goes, the post carries on.
    setPostingOpen(false);
    setPosition(null);
    setMedia(null);
  }, []);

  const cancelPosting = useCallback(() => {
    posting.cancel();
    setPostingOpen(false);
    setPosition((p) =>
      p ? { kind: p.kind, stage: p.kind === "story" ? "edit" : "details" } : p,
    );
  }, [posting]);

  const replaceMedia = useCallback(() => {
    posting.cancel();
    setPostingOpen(false);
    setMedia(null);
    setPosition((p) => (p ? { kind: p.kind, stage: "capture" } : p));
  }, [posting]);

  // A posting that failed and is dismissed goes back to its form with the
  // banner and Try Again (Figma "Reel Creator · Details · Error").
  const dismissFailed = useCallback(() => {
    posting.cancel();
    setPostingOpen(false);
    setCheckFailed(true);
    setPosition((p) =>
      p ? { kind: p.kind, stage: p.kind === "story" ? "edit" : "details" } : p,
    );
  }, [posting]);

  const goHome = useCallback(() => {
    posting.cancel();
    close();
    router.push("/dashboard");
  }, [posting, close, router]);

  const goBecomeDesigner = useCallback(() => {
    close();
  }, [close]);

  return {
    designer,
    canEveryone,
    position,
    kind,
    stage,
    media,
    camera,
    cameraOn,
    limitNote,
    editFailed,
    setEditFailed,
    looks,
    pickerOpen,
    setPickerOpen,
    text,
    setText,
    audience,
    setAudience,
    look,
    setLook,
    trim,
    setTrim,
    cover,
    setCover,
    uploadedCover,
    uploadCover,
    caption,
    setCaption,
    frames,
    checkFailed,
    postingOpen,
    job,
    jobMedia,
    open,
    close,
    switchKind,
    accept,
    retryCapture,
    startPost,
    leavePosting,
    cancelPosting,
    dismissFailed,
    retryPosting: posting.retry,
    askForReview: posting.askForReview,
    replaceMedia,
    goHome,
    goBecomeDesigner,
    setLimitNote,
  };
}
