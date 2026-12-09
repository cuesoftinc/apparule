// Reviews repository (R48): POST /requests/{id}/review, POST
// /reviews/{id}/reply, GET /profiles/{username}/reviews, GET
// /posts/{id}/reviews; photos go up through the same upload path as a thread
// attachment, one ticket per photo.
import { env } from "@/config/env";
import { ApiError, apiFetch } from "@/lib/api";
import type { Review, ReviewPage } from "../entities/review";
import {
  pollUntil,
  throughColdStart,
  uploadWithTicket,
  type UploadTicket,
} from "./upload";

interface PhotoBatch {
  id: string;
  status: string;
  items: { id: string }[];
  upload?: UploadTicket;
}

const enc = encodeURIComponent;

export const reviewsRepo = {
  /** GET /profiles/{username}/reviews — the designer's reviews with average and count. */
  ofDesigner: (username: string, cursor?: string) =>
    apiFetch<ReviewPage>(
      `/v1/profiles/${enc(username)}/reviews${cursor ? `?cursor=${enc(cursor)}` : ""}`,
    ),

  /** GET /posts/{id}/reviews — reviews of orders placed from one look. */
  ofPost: (postId: string, cursor?: string) =>
    apiFetch<ReviewPage>(
      `/v1/posts/${enc(postId)}/reviews${cursor ? `?cursor=${enc(cursor)}` : ""}`,
    ),

  /** POST /requests/{id}/review — the verified shopper, once per order. */
  create: (
    orderId: string,
    input: { rating: number; body: string; photo_ids: string[] },
  ) =>
    apiFetch<Review>(`/v1/requests/${enc(orderId)}/review`, {
      method: "POST",
      json: input,
    }),

  /** POST /reviews/{id}/reply — the designer's one reply. */
  reply: (reviewId: string, body: string) =>
    apiFetch<Review>(`/v1/reviews/${enc(reviewId)}/reply`, {
      method: "POST",
      json: { body },
    }),

  /**
   * Uploads review photos and returns their ids in order. Real backend: one
   * ticket per photo for the order, files to api/uploads, poll until the
   * gate has stored them. TEST_MODE: the mock's object-storage stand-in.
   */
  uploadPhotos: async (
    orderId: string,
    files: File[],
    onSafetyCheckStarting?: () => void,
  ): Promise<string[]> => {
    const ids: string[] = [];
    for (const file of files) {
      if (env.testMode) {
        const form = new FormData();
        form.set("image", file);
        form.set("kind", "post");
        const up = await apiFetch<{ id: string }>("/v1/media", {
          method: "POST",
          body: form,
        });
        ids.push(up.id);
        continue;
      }
      const batch = await apiFetch<PhotoBatch>(
        `/v1/requests/${enc(orderId)}/review-photos/tickets`,
        { method: "POST" },
      );
      const upload = batch.upload!;
      const field = upload.fields[0] ?? "images";
      await throughColdStart(
        () => uploadWithTicket(upload, [[field, file]]),
        onSafetyCheckStarting,
      );
      const ready = await pollUntil(
        () => apiFetch<PhotoBatch>(`/v1/media/batches/${batch.id}`),
        (b) => b.status === "ready",
        { intervalMs: 1000, timeoutMs: 60_000 },
      );
      if (ready.items.length !== 1) {
        throw new ApiError("upload_failed", "The photo didn't upload", 503);
      }
      ids.push(ready.items[0]!.id);
    }
    return ids;
  },
};
