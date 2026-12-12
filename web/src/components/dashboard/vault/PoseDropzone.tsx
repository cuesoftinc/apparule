"use client";

// The Media Dropzone of Figma file A (Web pages 07): one tile per pose in
// four states: empty (choose a file), dragging (drop to upload), ready (the
// photo with a remove control) and error (use a JPEG, PNG or WebP under
// 10 MB). Dropping or choosing a file hands it to the parent unchanged.
import { Button } from "@/components/ui/Button";
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { CircleAlert, Upload, X } from "@/components/icons";
import { useRef, useState } from "react";
import type { CapturePose } from "@/controllers/use-capture";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export const ACCEPT_IMAGES = "image/jpeg,image/png,image/webp";
export const MAX_IMAGE_BYTES = 10 * 1024 * 1024;
export const IMAGE_RULE = N_("Use a JPEG, PNG or WebP under 10 MB");

const LABEL: Record<CapturePose, string> = {
  front: N_("Front Photo"),
  side: N_("Side Photo"),
};

/** A file the tile accepts: JPEG, PNG or WebP, at most 10 MB. */
export function acceptableImage(file: File): boolean {
  return (
    ["image/jpeg", "image/png", "image/webp"].includes(file.type) &&
    file.size <= MAX_IMAGE_BYTES
  );
}

export interface PoseDropzoneProps {
  pose: CapturePose;
  /** Preview URL of the picked photo, or null. */
  previewUrl: string | null;
  /** The tile reads as failed (a QC retake or a rejected file). */
  failed: boolean;
  /** The failure is the file itself (type or size), so the tile names the rule; a retake asked for by the check does not. */
  fileRejected?: boolean;
  /** The picked photo is too dark to measure, so the tile asks for another. */
  tooDark?: boolean;
  disabled?: boolean;
  onFile: (file: File) => void;
  onRemove: () => void;
}

const CIRCLE = "grid size-12 place-items-center rounded-pill";

export function PoseDropzone({
  pose,
  previewUrl,
  failed,
  fileRejected = failed,
  tooDark = false,
  disabled = false,
  onFile,
  onRemove,
}: PoseDropzoneProps) {
  const t = useT();
  const inputRef = useRef<HTMLInputElement>(null);
  const [dragging, setDragging] = useState(false);
  const label = LABEL[pose];

  const input = (
    <FileInput
      ref={inputRef}
      accept={ACCEPT_IMAGES}
      hidden
      data-testid={`capture-file-${pose}`}
      onChange={(e) => {
        const file = e.target.files?.[0];
        if (file) onFile(file);
        e.target.value = "";
      }}
    />
  );

  if (previewUrl && !failed) {
    return (
      <div
        data-pose={pose}
        data-state="ready"
        className="relative aspect-square overflow-hidden rounded-2xl bg-border/30"
      >
        {/* eslint-disable-next-line @next/next/no-img-element -- local object URL preview */}
        <img
          src={previewUrl}
          alt={t("{label} preview", { label: label })}
          className="size-full object-cover"
        />
        <Pressable
          type="button"
          aria-label={t("Remove {label}", { label: label.toLowerCase() })}
          disabled={disabled}
          onClick={onRemove}
          className="absolute end-2 top-2 grid size-9 cursor-pointer place-items-center rounded-pill bg-scrim/60 text-on-accent transition-colors duration-120 ease-standard hover:bg-scrim/80 active:bg-scrim disabled:cursor-not-allowed motion-reduce:transition-none"
        >
          <X size={18} aria-hidden />
        </Pressable>
        {input}
      </div>
    );
  }

  const state = failed ? "error" : dragging ? "dragging" : "empty";
  return (
    <div
      data-pose={pose}
      data-state={state}
      role="group"
      aria-label={label}
      onDragOver={(e) => {
        e.preventDefault();
        if (!disabled) setDragging(true);
      }}
      onDragLeave={() => setDragging(false)}
      onDrop={(e) => {
        e.preventDefault();
        setDragging(false);
        const file = e.dataTransfer.files[0];
        if (file && !disabled) onFile(file);
      }}
      className={clsx(
        "flex aspect-square flex-col items-center justify-center gap-1 rounded-2xl border-2 border-dashed p-3 text-center transition-colors duration-120 ease-standard motion-reduce:transition-none",
        state === "error" && "border-error",
        state === "dragging" && "border-accent-start bg-accent-start/10",
        state === "empty" && "border-text-2/50",
      )}
    >
      <span
        className={clsx(
          CIRCLE,
          failed
            ? "bg-error/10 text-error"
            : "bg-accent-start/14 text-accent-start",
          "mb-1 size-11",
        )}
        aria-hidden
      >
        {failed ? <CircleAlert size={22} /> : <Upload size={22} />}
      </span>
      <span className="text-body font-semibold text-text">{label}</span>
      {state === "dragging" ? (
        <span className="text-caption text-text-2">{t("Drop to upload")}</span>
      ) : (
        <>
          {failed && tooDark ? (
            <span role="alert" className="text-caption text-error">
              {t("Too dark — move to brighter light")}
            </span>
          ) : failed && fileRejected ? (
            <span role="alert" className="text-caption text-error">
              {IMAGE_RULE}
            </span>
          ) : (
            <span className="text-caption text-text-2">
              {t("Drop a photo or choose a file")}
            </span>
          )}
          <Button
            kind="secondary"
            size="md"
            type="button"
            disabled={disabled}
            onClick={() => inputRef.current?.click()}
            className="mt-2"
          >
            {tooDark ? t("Use another photo") : t("Choose File")}
          </Button>
        </>
      )}
      {input}
    </div>
  );
}
