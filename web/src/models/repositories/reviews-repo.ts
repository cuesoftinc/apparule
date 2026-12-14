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
   * ticket for all the photos of the order, files to api/uploads, poll until the
   * gate has stored them. TEST_MODE: the mock's object-storage stand-in.
   */
  uploadPhotos: async (
    orderId: string,
    files: File[],
    onSafetyCheckStarting?: () => void,
  ): Promise<string[]> => {
    if (env.testMode) {
      const ids: string[] = [];
      for (const file of files) {
        const form = new FormData();
        form.set("image", file);
        form.set("kind", "post");
        const up = await apiFetch<{ id: string }>("/v1/media", {
          method: "POST",
          body: form,
        });
        ids.push(up.id);
      }
      return ids;
    }
    // One ticket for all the photos: the API takes a count of 1 to 3.
    const batch = await apiFetch<PhotoBatch>(
      `/v1/requests/${enc(orderId)}/review-photos/tickets`,
      { method: "POST", json: { count: files.length } },
    );
    const upload = batch.upload!;
    const field = upload.fields[0] ?? "images";
    await throughColdStart(
      (sent) =>
        uploadWithTicket(
          upload,
          files.map((file) => [field, file]),
          sent,
        ),
      onSafetyCheckStarting,
    );
    const ready = await pollUntil(
      () => apiFetch<PhotoBatch>(`/v1/media/batches/${batch.id}`),
      (b) => b.status === "ready",
      { intervalMs: 1000, timeoutMs: 60_000 },
    );
    if (ready.items.length !== files.length) {
      throw new ApiError("upload_failed", "The photos didn't upload", 503);
    }
    return ready.items.map((item) => item.id);
  },
};
