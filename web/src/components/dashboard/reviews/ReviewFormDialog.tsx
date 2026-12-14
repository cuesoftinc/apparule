"use client";

// ReviewFormDialog — the shopper rates a delivered order: stars, words and up
// to three photos, once. Photos go up through the same upload path as a
// thread attachment and the safety check.
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { useRef, useState } from "react";
import { blobSrc } from "@/lib/blob-url";
import { ImagePlus, X } from "@/components/icons";
import type { Review } from "@/models";
import { REVIEW_MAX_CHARS, REVIEW_MAX_PHOTOS } from "@/models";
import { reviewsRepo } from "@/models/repositories/reviews-repo";
import { ApiError } from "@/lib/api";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Sheet } from "@/components/ui/Sheet";
import { StarPicker } from "./Stars";
import { useT } from "@/i18n/I18nProvider";
import { tNow } from "@/i18n/marker";

function failure(error: unknown): string {
  if (error instanceof ApiError && error.status === 409) {
    return error.message;
  }
  return tNow("Couldn't send your review — try again.");
}

export function ReviewFormDialog({
  orderId,
  designerName,
  open,
  onOpenChange,
  onSent,
}: {
  orderId: string;
  designerName: string;
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onSent: (review: Review) => void;
}) {
  const t = useT();
  const [rating, setRating] = useState(0);
  const [body, setBody] = useState("");
  const [files, setFiles] = useState<File[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [status, setStatus] = useState<string | null>(null);
  const picker = useRef<HTMLInputElement>(null);
  const text = body.trim();
  const valid = rating > 0 && text.length > 0;

  const reset = () => {
    setRating(0);
    setBody("");
    setFiles([]);
    setError(null);
    setStatus(null);
  };

  const submit = async () => {
    setBusy(true);
    setError(null);
    try {
      const photo_ids = files.length
        ? await reviewsRepo.uploadPhotos(orderId, files, () =>
            setStatus("Starting the safety check, up to four minutes"),
          )
        : [];
      const review = await reviewsRepo.create(orderId, {
        rating,
        body: text,
        photo_ids,
      });
      reset();
      onSent(review);
    } catch (e) {
      setError(failure(e));
    } finally {
      setBusy(false);
      setStatus(null);
    }
  };

  return (
    <Sheet
      open={open}
      onOpenChange={(next) => {
        if (!next) reset();
        onOpenChange(next);
      }}
      title={t("Rate This Order")}
      centered
      size="narrow"
    >
      <form
        className="flex flex-col gap-4"
        onSubmit={(e) => {
          e.preventDefault();
          if (valid && !busy) void submit();
        }}
      >
        <p className="text-body text-text-2">
          {t("How was your order from {name}? You can review it once.", {
            name: designerName,
          })}
        </p>
        <StarPicker value={rating} onChange={setRating} />
        <Input
          kind="textarea"
          aria-label={t("Your review")}
          placeholder={t(
            "Tell others about the fit, the fabric and the finish",
          )}
          maxLength={REVIEW_MAX_CHARS}
          value={body}
          onChange={(e) => setBody(e.target.value)}
        />
        <div className="flex flex-col gap-2">
          <span className="text-caption text-text-2">
            {t("Photos (optional, up to {count})", {
              count: REVIEW_MAX_PHOTOS,
            })}
          </span>
          <div className="flex flex-wrap gap-2">
            {files.map((file, i) => (
              <span
                key={`${file.name}-${i}`}
                className="relative size-20 overflow-hidden rounded-card bg-border/40"
              >
                {/* eslint-disable-next-line @next/next/no-img-element -- local preview */}
                <img
                  data-image-size="local"
                  src={blobSrc(URL.createObjectURL(file))}
                  alt={t("Photo {number} of your review", { number: i + 1 })}
                  className="size-full object-cover"
                />
                <Pressable
                  type="button"
                  aria-label={t("Remove photo {number}", { number: i + 1 })}
                  onClick={() => setFiles(files.filter((_, j) => j !== i))}
                  className="absolute end-1 top-1 grid size-6 cursor-pointer place-items-center rounded-pill bg-bg-elev/90 text-text hover:bg-hover focus-visible:outline-2 focus-visible:outline-accent-start"
                >
                  <X size={14} aria-hidden />
                </Pressable>
              </span>
            ))}
            {files.length < REVIEW_MAX_PHOTOS ? (
              <Pressable
                type="button"
                onClick={() => picker.current?.click()}
                aria-label={t("Add a photo")}
                className="grid size-20 cursor-pointer place-items-center rounded-card border border-dashed border-border text-text-2 transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start motion-reduce:transition-none"
              >
                <ImagePlus size={24} aria-hidden />
              </Pressable>
            ) : null}
          </div>
          <FileInput
            ref={picker}
            accept="image/jpeg,image/png,image/webp"
            multiple
            hidden
            data-testid="review-photo-input"
            onChange={(e) => {
              const picked = Array.from(e.target.files ?? []);
              setFiles((current) =>
                [...current, ...picked].slice(0, REVIEW_MAX_PHOTOS),
              );
              e.target.value = "";
            }}
          />
        </div>
        {status ? (
          <p role="status" className="text-caption text-text-2">
            {status}
          </p>
        ) : null}
        {error ? (
          <p role="alert" className="text-caption text-error">
            {error}
          </p>
        ) : null}
        <footer className="flex gap-2">
          <Button
            kind="secondary"
            className="flex-1"
            onClick={() => onOpenChange(false)}
          >
            {t("Cancel")}
          </Button>
          <Button
            kind="primary"
            type="submit"
            className="flex-1"
            disabled={!valid}
            loading={busy}
          >
            {t("Send Review")}
          </Button>
        </footer>
      </form>
    </Sheet>
  );
}
