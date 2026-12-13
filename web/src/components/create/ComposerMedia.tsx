"use client";

// Media side of the composer (Figma "Media Dropzone", "Media Grid", "Photo",
// "Add Photos"): the empty drop target; once photos are added, from 744 the
// cover at the drop target's size over a grid of photos that spans the
// column (4 across, 5 from 1280), on a phone the grid of 110 px tiles; remove
// and drag-reorder, the Add Photos tile (it lights while a file is dragged
// over it) and the count line. Click or Enter opens the file picker; a photo moves
// with the mouse, or with Alt and the arrow keys.
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import { Upload, X } from "@/components/icons";
import {
  forwardRef,
  useImperativeHandle,
  useRef,
  useState,
  type DragEvent,
  type KeyboardEvent,
  type ReactNode,
} from "react";
import { Button } from "@/components/ui/Button";
import { MAX_PHOTOS, type ComposerPhoto } from "@/controllers/use-composer";
import { useT } from "@/i18n/I18nProvider";

const ACCEPT = "image/jpeg,image/png,image/webp";

function carriesFiles(event: DragEvent): boolean {
  return [...event.dataTransfer.types].includes("Files");
}

function Badge() {
  return (
    <span
      aria-hidden
      className="grid size-12 place-items-center rounded-pill bg-accent-tint text-accent"
    >
      <Upload size={24} />
    </span>
  );
}

function DropTarget({
  className,
  dragging,
  onDragging,
  onFiles,
  onPick,
  children,
  label,
  testId,
}: {
  className: string;
  dragging: boolean;
  onDragging: (on: boolean) => void;
  onFiles: (files: File[]) => void;
  onPick: () => void;
  children: ReactNode;
  label: string;
  testId: string;
}) {
  return (
    <div
      role="button"
      tabIndex={0}
      aria-label={label}
      data-testid={testId}
      data-state={dragging ? "dragging" : "idle"}
      onClick={onPick}
      onKeyDown={(event: KeyboardEvent) => {
        if (event.key === "Enter" || event.key === " ") {
          event.preventDefault();
          onPick();
        }
      }}
      onDragEnter={(event) => {
        if (carriesFiles(event)) {
          event.preventDefault();
          onDragging(true);
        }
      }}
      onDragOver={(event) => {
        if (carriesFiles(event)) event.preventDefault();
      }}
      onDragLeave={() => onDragging(false)}
      onDrop={(event) => {
        if (!carriesFiles(event)) return;
        event.preventDefault();
        onDragging(false);
        onFiles([...event.dataTransfer.files]);
      }}
      className={clsx(
        "flex cursor-pointer flex-col items-center justify-center gap-2 overflow-hidden rounded-2xl border-[1.5px] border-dashed text-center",
        "transition-colors duration-120 ease-standard motion-reduce:transition-none",
        dragging
          ? "border-accent bg-accent-tint"
          : "border-line-strong bg-bg-elev hover:bg-hover active:bg-pressed",
        className,
      )}
    >
      {children}
    </div>
  );
}

/** The cover stage's shape before the photo loads: portrait 4:5, as outfit photos are shot. */
const STAGE_RATIO = 4 / 5;
/** The stage takes the photo's own shape between these, so only an extreme photo is letterboxed. */
const STAGE_MIN = 3 / 5;
const STAGE_MAX = 8 / 5;

/**
 * The cover from 744: the whole photo (never cropped, so no head is cut)
 * in a stage of the photo's own shape, with the Cover pill at the photo's
 * bottom-left corner, not on the empty band of an extreme photo.
 */
function CoverStage({ src }: { src: string }) {
  const t = useT();
  const [ratio, setRatio] = useState(STAGE_RATIO);
  const stage = Math.min(STAGE_MAX, Math.max(STAGE_MIN, ratio));
  // the photo's inset inside the stage, as a share of the stage's sides
  const insetX = ratio < stage ? (1 - ratio / stage) / 2 : 0;
  const insetY = ratio > stage ? (1 - stage / ratio) / 2 : 0;
  return (
    <figure
      data-testid="composer-stage"
      style={{ aspectRatio: stage }}
      className="relative hidden w-full overflow-hidden rounded-2xl bg-raised md:block"
    >
      {/* eslint-disable-next-line @next/next/no-img-element -- local blob URLs */}
      <img
        src={src}
        alt=""
        draggable={false}
        onLoad={(event) => {
          const img = event.currentTarget;
          if (img.naturalWidth > 0 && img.naturalHeight > 0)
            setRatio(img.naturalWidth / img.naturalHeight);
        }}
        className="size-full object-contain"
      />
      <figcaption
        data-testid="composer-cover-pill"
        style={{
          left: `calc(${(insetX * 100).toFixed(3)}% + 12px)`,
          bottom: `calc(${(insetY * 100).toFixed(3)}% + 12px)`,
        }}
        className="absolute rounded-pill bg-media-pill px-3 py-1.5 text-caption font-semibold text-on-media"
      >
        {t("Cover")}
      </figcaption>
    </figure>
  );
}

export interface ComposerMediaHandle {
  /** Opens the file picker (Replace Photo). */
  open: () => void;
}

export const ComposerMedia = forwardRef<
  ComposerMediaHandle,
  {
    photos: ComposerPhoto[];
    dropError: string | null;
    onFiles: (files: File[]) => void;
    onRemove: (localId: string) => void;
    onMove: (from: number, to: number) => void;
    disabled?: boolean;
  }
>(function ComposerMedia(
  { photos, dropError, onFiles, onRemove, onMove, disabled },
  ref,
) {
  const t = useT();
  const input = useRef<HTMLInputElement>(null);
  useImperativeHandle(ref, () => ({ open: () => input.current?.click() }), []);
  const [dragging, setDragging] = useState(false);
  const reorder = useRef<number | null>(null);
  const [over, setOver] = useState<number | null>(null);
  const [note, setNote] = useState("");
  const pick = () => {
    if (!disabled) input.current?.click();
  };
  const full = photos.length >= MAX_PHOTOS;

  return (
    <div className="flex flex-col gap-2">
      {photos.length === 0 ? (
        <>
          <DropTarget
            className="aspect-[408/350] w-full px-4 max-md:min-h-[240px] max-md:aspect-auto"
            dragging={dragging}
            onDragging={setDragging}
            onFiles={onFiles}
            onPick={pick}
            label={t("Add up to 10 photos")}
            testId="composer-dropzone"
          >
            <Badge />
            <span className="text-body font-semibold text-text">
              {t("Add Up to 10 Photos")}
            </span>
            <span className="text-micro text-text-2">
              <span className="pointer-coarse:hidden">
                {t("Drop a photo or choose a file")}
              </span>
              <span className="hidden pointer-coarse:inline">
                {t("Choose a photo from your device")}
              </span>
            </span>
            <Button
              kind="secondary"
              size="sm"
              tabIndex={-1}
              aria-hidden
              className="pointer-events-none w-[140px]"
            >
              {t("Choose File")}
            </Button>
          </DropTarget>
          <p className="text-micro text-text-2">
            <span className="pointer-coarse:hidden">
              {t("Drop photos here or choose files")}
            </span>
            <span className="hidden pointer-coarse:inline">
              {t("Choose photos")}
            </span>
          </p>
        </>
      ) : (
        <>
          {/* From 744 the cover, in the portrait 4:5 stage outfit photos
              are shot in, over the photos that share the column's width. */}
          <CoverStage key={photos[0].localId} src={photos[0].previewUrl} />
          <ul
            data-testid="composer-tiles"
            className="grid grid-cols-[repeat(auto-fill,110px)] gap-2 md:grid-cols-4 xl:grid-cols-5"
          >
            {photos.map((photo, index) => (
              <li
                key={photo.localId}
                draggable={!disabled}
                data-testid="composer-tile"
                data-over={over === index || undefined}
                onDragStart={(event) => {
                  reorder.current = index;
                  event.dataTransfer.effectAllowed = "move";
                  event.dataTransfer.setData("text/plain", String(index));
                }}
                onDragOver={(event) => {
                  if (reorder.current !== null) {
                    event.preventDefault();
                    setOver(index);
                  }
                }}
                onDragLeave={() => setOver(null)}
                onDrop={(event) => {
                  if (reorder.current === null) return;
                  event.preventDefault();
                  onMove(reorder.current, index);
                  reorder.current = null;
                  setOver(null);
                }}
                onDragEnd={() => {
                  reorder.current = null;
                  setOver(null);
                }}
                className={clsx(
                  "relative aspect-[3/4] overflow-hidden rounded-2xl bg-raised",
                  over === index && "ring-2 ring-accent",
                )}
              >
                {/* eslint-disable-next-line @next/next/no-img-element -- local blob URLs */}
                <img
                  src={photo.previewUrl}
                  alt={t("Photo {number} of {total}", {
                    number: index + 1,
                    total: photos.length,
                  })}
                  draggable={false}
                  className="size-full cursor-grab object-cover"
                />
                <Pressable
                  type="button"
                  aria-label={t(
                    "Photo {number}: press Alt and an arrow key to move it",
                    { number: index + 1 },
                  )}
                  disabled={disabled}
                  onKeyDown={(event) => {
                    if (!event.altKey) return;
                    const to =
                      event.key === "ArrowLeft" || event.key === "ArrowUp"
                        ? index - 1
                        : event.key === "ArrowRight" ||
                            event.key === "ArrowDown"
                          ? index + 1
                          : null;
                    if (to === null || to < 0 || to >= photos.length) return;
                    event.preventDefault();
                    onMove(index, to);
                    setNote(`Photo moved to position ${to + 1}`);
                  }}
                  className="absolute inset-0 cursor-grab rounded-2xl outline-none focus-visible:ring-2 focus-visible:ring-accent"
                />
                <Pressable
                  type="button"
                  aria-label={t("Remove photo {number}", { number: index + 1 })}
                  disabled={disabled}
                  onClick={() => onRemove(photo.localId)}
                  className="absolute end-1 top-1 grid size-11 cursor-pointer place-items-center"
                >
                  <span className="grid size-7 place-items-center rounded-pill bg-scrim/70 text-on-media transition-colors duration-120 ease-standard hover:bg-scrim motion-reduce:transition-none">
                    <X size={16} aria-hidden />
                  </span>
                </Pressable>
              </li>
            ))}
            {!full ? (
              <li className="aspect-[3/4]">
                <DropTarget
                  className="size-full px-2"
                  dragging={dragging}
                  onDragging={setDragging}
                  onFiles={onFiles}
                  onPick={pick}
                  label={t("Add photos")}
                  testId="composer-add"
                >
                  <Badge />
                  <span className="text-body font-semibold text-text">
                    {t("Add Photos")}
                  </span>
                </DropTarget>
              </li>
            ) : null}
          </ul>
          <p className="text-micro text-text-2">
            {photos.length} {t("of")} {MAX_PHOTOS}{" "}
            {t("· drag to reorder, the first photo is the cover")}
          </p>
        </>
      )}
      {dropError ? (
        <p role="alert" className="text-micro text-error">
          {dropError}
        </p>
      ) : null}
      <p role="status" aria-live="polite" className="sr-only">
        {note}
      </p>
      <FileInput
        ref={input}
        accept={ACCEPT}
        multiple
        hidden
        data-testid="media-input"
        onChange={(event) => {
          onFiles([...(event.target.files ?? [])]);
          event.target.value = "";
        }}
      />
    </div>
  );
});
