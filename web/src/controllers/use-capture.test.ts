// Capture controller — MI-12 processing beat, per-pose QC failure mapping
// (M-10 two-photo canon), save / retake semantics (flows/vault.md §1).
import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook } from "@testing-library/react";
import { ApiError } from "@/lib/api";

const createCaptureSession = vi.fn();
const saveSession = vi.fn();
const deleteSession = vi.fn();
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: {
    createCaptureSession: (...a: unknown[]) => createCaptureSession(...a),
    saveSession: (...a: unknown[]) => saveSession(...a),
    deleteSession: (...a: unknown[]) => deleteSession(...a),
  },
}));

import { useCapture, type CaptureOutcome } from "./use-capture";

const pendingSession = {
  id: "sess-p",
  customer_id: "acc-kiki",
  method: "mediapipe_2d_v2",
  input_height_cm: 168,
  status: "pending_save",
  measurements: [],
  pipeline_meta: {},
  created_at: new Date().toISOString(),
};

const front = new File(["x"], "front.jpg", { type: "image/jpeg" });
const side = new File(["x"], "side.jpg", { type: "image/jpeg" });

beforeEach(() => {
  createCaptureSession.mockReset();
  saveSession.mockReset();
  deleteSession.mockReset();
  // jsdom lacks createObjectURL
  URL.createObjectURL ??= () => "blob:mock";
  vi.stubGlobal(
    "URL",
    Object.assign(URL, { createObjectURL: () => "blob:mock" }),
  );
});

describe("useCapture", () => {
  it("sends a given weight along with the photos and height (R38)", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockResolvedValue(pendingSession);
      const { result } = renderHook(() => useCapture(vi.fn()));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 168, 68.5);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      expect(createCaptureSession).toHaveBeenCalledWith(
        front,
        side,
        168,
        expect.any(String),
        expect.any(Function),
        68.5,
      );
    } finally {
      vi.useRealTimers();
    }
  });

  it("paces the mock's instant answer behind the processing beat", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockResolvedValue(pendingSession);
      const onSaved = vi.fn();
      const { result } = renderHook(() => useCapture(onSaved));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 168);
      });
      expect(result.current.phase).toBe("processing");
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      expect(result.current.phase).toBe("results");
      expect(result.current.pending?.id).toBe("sess-p");
      // both files + height rode one request with one idempotency key
      expect(createCaptureSession).toHaveBeenCalledWith(
        front,
        side,
        168,
        expect.any(String),
        expect.any(Function),
        null,
      );
    } finally {
      vi.useRealTimers();
    }
  });

  it("takes a capture on a client's behalf, with the weight (R21, R38)", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockResolvedValue(pendingSession);
      const { result } = renderHook(() => useCapture(vi.fn(), "client-1"));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 170, 68.5);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      expect(createCaptureSession).toHaveBeenCalledWith(
        front,
        side,
        170,
        expect.any(String),
        expect.any(Function),
        68.5,
        { clientId: "client-1" },
      );
    } finally {
      vi.useRealTimers();
    }
  });

  it("maps QC failures to code + guidance + failing pose (per-pose QC)", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockRejectedValue(
        new ApiError(
          "not_side_profile",
          "Turn your right side to the camera",
          422,
          {
            guidance: "Turn your right side to the camera",
            pose: "side",
          },
        ),
      );
      const { result } = renderHook(() => useCapture(vi.fn()));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 168);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      // The failure returns to the form (the failing pose re-uploads) —
      // never a dead-end phase.
      expect(result.current.phase).toBe("idle");
      expect(result.current.qcFailure).toEqual({
        code: "not_side_profile",
        guidance: "Turn your right side to the camera",
        pose: "side",
        poses: ["side"],
      });
      // Re-picking the failing pose clears the error; an accepted pose's
      // re-pick changes nothing.
      act(() => result.current.repick("front"));
      expect(result.current.qcFailure?.poses).toEqual(["side"]);
      act(() => result.current.repick("side"));
      expect(result.current.qcFailure).toBeNull();
    } finally {
      vi.useRealTimers();
    }
  });

  it("a not_measurable refusal fails both poses until both are re-picked", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockRejectedValue(
        new ApiError(
          "not_measurable",
          "We could not measure these photos",
          422,
          {
            guidance: "We could not measure these photos",
            pose: "front",
          },
        ),
      );
      const { result } = renderHook(() => useCapture(vi.fn()));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 168);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      expect(result.current.phase).toBe("idle");
      expect(result.current.qcFailure?.poses).toEqual(["front", "side"]);
      act(() => result.current.repick("front"));
      expect(result.current.qcFailure?.poses).toEqual(["side"]);
      act(() => result.current.repick("side"));
      expect(result.current.qcFailure).toBeNull();
    } finally {
      vi.useRealTimers();
    }
  });

  it("defaults an un-posed failure to the front pose", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockRejectedValue(
        new ApiError("blurry", "Hold steady and retake", 422, {
          guidance: "Hold steady and retake",
        }),
      );
      const { result } = renderHook(() => useCapture(vi.fn()));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 168);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      expect(result.current.qcFailure?.pose).toBe("front");
    } finally {
      vi.useRealTimers();
    }
  });

  it("reports how each upload ended; a network failure is not a QC failure", async () => {
    vi.useFakeTimers();
    try {
      const { result } = renderHook(() => useCapture(vi.fn()));
      const run = async (): Promise<CaptureOutcome> => {
        let outcome!: Promise<CaptureOutcome>;
        act(() => {
          outcome = result.current.upload(front, side, 168);
        });
        let value!: CaptureOutcome;
        await act(async () => {
          await vi.advanceTimersByTimeAsync(1900);
          value = await outcome;
        });
        return value;
      };

      createCaptureSession.mockResolvedValueOnce(pendingSession);
      expect(await run()).toBe("results");

      createCaptureSession.mockRejectedValueOnce(
        new ApiError("blurry", "Hold steady and retake", 422, {
          pose: "side",
          guidance: "Hold steady and retake",
        }),
      );
      expect(await run()).toBe("qc");
      expect(result.current.problem).toBeNull();

      // Photos that uploaded and were not measured are not a lost connection.
      createCaptureSession.mockRejectedValueOnce(
        new ApiError("pipeline_busy", "Measuring took too long", 503),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({ kind: "measuring" });
      expect(result.current.qcFailure).toBeNull();

      createCaptureSession.mockRejectedValueOnce(
        new ApiError("results_unreachable", "No result", 0),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({ kind: "results_unreachable" });

      // An answer no state names is the API's error, not the connection.
      createCaptureSession.mockRejectedValueOnce(
        new ApiError("internal", "Something broke", 500),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({ kind: "server" });

      // Each answer a capture can get before QC has its own state.
      createCaptureSession.mockRejectedValueOnce(
        new ApiError(
          "uploads_paused",
          "Several of your uploads were turned away, so uploads are paused for now. Try again in 42 minutes.",
          429,
        ),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({
        kind: "paused",
        message:
          "Several of your uploads were turned away, so uploads are paused for now. Try again in 42 minutes.",
      });

      createCaptureSession.mockRejectedValueOnce(
        new ApiError(
          "service_unavailable",
          "Uploads are temporarily unavailable",
          503,
          {
            reason: "moderation_unavailable",
            retry_after: 30,
          },
        ),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({ kind: "safety_unavailable" });

      // A capture limit or the daily quota names its own end.
      for (const message of [
        "Daily upload limit reached. Try again in 5 hours.",
        "You've sent a lot of measurement photos. Try again in 1 minute.",
      ]) {
        createCaptureSession.mockRejectedValueOnce(
          new ApiError("rate_limited", message, 429),
        );
        expect(await run()).toBe("error");
        expect(result.current.problem).toEqual({ kind: "limited", message });
      }

      createCaptureSession.mockRejectedValueOnce(
        new ApiError("capability_unavailable", "This isn't available", 503, {
          capability: "uploads_images",
        }),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({ kind: "uploads_off" });

      createCaptureSession.mockRejectedValueOnce(
        new ApiError(
          "ai_processing_off",
          "Photo processing is off in Privacy settings",
          409,
        ),
      );
      expect(await run()).toBe("error");
      expect(result.current.problem).toEqual({ kind: "photo_processing_off" });

      // A lost connection that the three retries do not get past.
      createCaptureSession.mockRejectedValue(new TypeError("offline"));
      let offline!: Promise<CaptureOutcome>;
      act(() => {
        offline = result.current.upload(front, side, 168);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(10_000);
        await offline;
      });
      expect(await offline).toBe("error");
      expect(result.current.problem).toEqual({ kind: "network" });
      expect(result.current.phase).toBe("idle");
    } finally {
      vi.useRealTimers();
    }
  });

  it("save completes the pending session; retake purges it", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockResolvedValue(pendingSession);
      saveSession.mockResolvedValue({ ...pendingSession, status: "complete" });
      deleteSession.mockResolvedValue(undefined);
      const onSaved = vi.fn();
      const { result } = renderHook(() => useCapture(onSaved));
      let uploadPromise: Promise<CaptureOutcome>;
      act(() => {
        uploadPromise = result.current.upload(front, side, 168);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      await act(() => result.current.save());
      expect(onSaved).toHaveBeenCalledWith(
        expect.objectContaining({ status: "complete" }),
      );
      expect(result.current.phase).toBe("idle");

      // retake path
      act(() => {
        uploadPromise = result.current.upload(front, side, 168);
      });
      await act(async () => {
        await vi.advanceTimersByTimeAsync(1900);
        await uploadPromise!;
      });
      await act(() => result.current.retake());
      expect(deleteSession).toHaveBeenCalledWith("sess-p");
      expect(result.current.phase).toBe("idle");
    } finally {
      vi.useRealTimers();
    }
  });
});

describe("useCapture sending the same photos again", () => {
  const run = async (
    result: { current: ReturnType<typeof useCapture> },
    files: [File, File] = [front, side],
  ): Promise<CaptureOutcome> => {
    let outcome!: Promise<CaptureOutcome>;
    act(() => {
      outcome = result.current.upload(files[0], files[1], 168);
    });
    let value!: CaptureOutcome;
    await act(async () => {
      await vi.advanceTimersByTimeAsync(10_000);
      value = await outcome;
    });
    return value;
  };

  it("retries a lost connection three times with the same key", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession
        .mockRejectedValueOnce(new TypeError("Network request failed"))
        .mockRejectedValueOnce(new TypeError("Network request failed"))
        .mockRejectedValueOnce(new TypeError("Network request failed"))
        .mockResolvedValueOnce(pendingSession);
      const { result } = renderHook(() => useCapture(vi.fn()));
      expect(await run(result)).toBe("results");
      expect(createCaptureSession).toHaveBeenCalledTimes(4);
      const keys = createCaptureSession.mock.calls.map((c) => c[3]);
      expect(new Set(keys).size).toBe(1);
    } finally {
      vi.useRealTimers();
    }
  });

  it("Try Again with the same photos keeps the key; new photos get a new one", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession.mockRejectedValue(
        new TypeError("Network request failed"),
      );
      const { result } = renderHook(() => useCapture(vi.fn()));
      expect(await run(result)).toBe("error");
      expect(result.current.problem).toEqual({ kind: "network" });
      const first = createCaptureSession.mock.calls.at(-1)![3];
      expect(await run(result)).toBe("error");
      expect(createCaptureSession.mock.calls.at(-1)![3]).toBe(first);
      const other = new File(["y"], "front2.jpg", { type: "image/jpeg" });
      expect(await run(result, [other, side])).toBe("error");
      expect(createCaptureSession.mock.calls.at(-1)![3]).not.toBe(first);
    } finally {
      vi.useRealTimers();
    }
  });

  it("Try Again after the measuring failed is a new attempt with a new key", async () => {
    vi.useFakeTimers();
    try {
      createCaptureSession
        .mockRejectedValueOnce(
          new ApiError("pipeline_busy", "Measuring took too long", 503),
        )
        .mockResolvedValueOnce(pendingSession);
      const { result } = renderHook(() => useCapture(vi.fn()));
      expect(await run(result)).toBe("error");
      expect(result.current.problem).toEqual({ kind: "measuring" });
      const failed = createCaptureSession.mock.calls.at(-1)![3];
      // The same photos and height: the old key would answer the failed
      // session with no ticket, so the photos would never be sent.
      expect(await run(result)).toBe("results");
      expect(createCaptureSession.mock.calls.at(-1)![3]).not.toBe(failed);
    } finally {
      vi.useRealTimers();
    }
  });
});
