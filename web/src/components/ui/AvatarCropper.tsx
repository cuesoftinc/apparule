"use client";

// AvatarCropper — the square crop step of the profile photo: the person
// moves (drag or arrow keys) and scales (slider, + and -, wheel) the photo
// under a circle guide on a square stage, then chooses. Output is a square
// JPEG, at most 1024 px and never above the source's own pixels.
import { Button } from "@/components/ui/Button";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { RangeInput } from "@/components/ui/Input";
import {
  AVATAR_MAX_ZOOM,
  clampView,
  coverScale,
  cropRect,
  encodeSquareJpeg,
  outputSide,
  type CropView,
  type Natural,
  type SquareRequest,
} from "@/lib/avatar-crop";
import { useT } from "@/i18n/I18nProvider";
import { ZoomIn, ZoomOut } from "@/components/icons";
import { useEffect, useRef, useState, type KeyboardEvent } from "react";

/** The stage's side in CSS px; it fits a 320 px phone with 16 px edges. */
export const CROP_STAGE = 288;
const NUDGE = 8;
const ZOOM_STEP = 0.1;

export interface AvatarCropperProps {
  /** An object URL of the chosen photo. */
  src: string;
  onCancel: () => void;
  /** Receives the square JPEG. */
  onChoose: (picture: Blob) => void;
  /** Draws the square; the default uses a canvas. */
  encode?: (request: SquareRequest) => Promise<Blob>;
}

export function AvatarCropper({
  src,
  onCancel,
  onChoose,
  encode = encodeSquareJpeg,
}: AvatarCropperProps) {
  const t = useT();
  const imageRef = useRef<HTMLImageElement>(null);
  const stageRef = useRef<HTMLDivElement>(null);
  const drag = useRef<{ x: number; y: number; view: CropView } | null>(null);
  const [natural, setNatural] = useState<Natural | null>(null);
  const [unreadable, setUnreadable] = useState(false);
  const [view, setView] = useState<CropView>({ zoom: 1, x: 0, y: 0 });
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);

  const update = (next: CropView) =>
    setView(natural ? clampView(next, natural, CROP_STAGE) : next);

  // The wheel zooms; a React handler is passive and cannot hold the page still.
  useEffect(() => {
    const stage = stageRef.current;
    if (!stage || !natural) return;
    const onWheel = (event: WheelEvent) => {
      event.preventDefault();
      setView(
        clampView(
          { ...view, zoom: view.zoom - event.deltaY * 0.002 },
          natural,
          CROP_STAGE,
        ),
      );
    };
    stage.addEventListener("wheel", onWheel, { passive: false });
    return () => stage.removeEventListener("wheel", onWheel);
  }, [natural, view]);

  const onKeyDown = (event: KeyboardEvent<HTMLDivElement>) => {
    const step = event.shiftKey ? NUDGE * 4 : NUDGE;
    const moves: Record<string, [number, number]> = {
      ArrowLeft: [-step, 0],
      ArrowRight: [step, 0],
      ArrowUp: [0, -step],
      ArrowDown: [0, step],
    };
    const move = moves[event.key];
    if (move) {
      event.preventDefault();
      update({ ...view, x: view.x + move[0], y: view.y + move[1] });
    } else if (event.key === "+" || event.key === "=") {
      event.preventDefault();
      update({ ...view, zoom: view.zoom + ZOOM_STEP });
    } else if (event.key === "-") {
      event.preventDefault();
      update({ ...view, zoom: view.zoom - ZOOM_STEP });
    }
  };

  const choose = async () => {
    const image = imageRef.current;
    if (!image || !natural || busy) return;
    setBusy(true);
    setFailed(false);
    try {
      const { sx, sy, side } = cropRect(view, natural, CROP_STAGE);
      onChoose(await encode({ image, sx, sy, side, size: outputSide(side) }));
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  };

  const scale = natural ? coverScale(natural, CROP_STAGE) * view.zoom : 1;

  return (
    <div className="flex flex-col gap-4" data-testid="avatar-cropper">
      <div
        ref={stageRef}
        tabIndex={0}
        role="group"
        aria-label={t("Move and Scale")}
        data-testid="crop-stage"
        onKeyDown={onKeyDown}
        onPointerDown={(event) => {
          if (!natural) return;
          event.currentTarget.setPointerCapture(event.pointerId);
          drag.current = { x: event.clientX, y: event.clientY, view };
        }}
        onPointerMove={(event) => {
          const start = drag.current;
          if (!start) return;
          update({
            ...start.view,
            x: start.view.x + event.clientX - start.x,
            y: start.view.y + event.clientY - start.y,
          });
        }}
        onPointerUp={() => (drag.current = null)}
        onPointerCancel={() => (drag.current = null)}
        style={{ width: CROP_STAGE, height: CROP_STAGE }}
        className="relative mx-auto max-w-full cursor-grab touch-none select-none overflow-hidden rounded-card bg-border active:cursor-grabbing"
      >
        {/* eslint-disable-next-line @next/next/no-img-element -- a local object URL, drawn at its own pixels */}
        <img
          data-image-size="local"
          ref={imageRef}
          src={src}
          alt=""
          draggable={false}
          onLoad={(event) => {
            const { naturalWidth, naturalHeight } = event.currentTarget;
            if (naturalWidth > 0 && naturalHeight > 0) {
              setNatural({ width: naturalWidth, height: naturalHeight });
            } else {
              setUnreadable(true);
            }
          }}
          onError={() => setUnreadable(true)}
          style={
            natural
              ? {
                  width: natural.width * scale,
                  height: natural.height * scale,
                  transform: `translate(calc(-50% + ${view.x}px), calc(-50% + ${view.y}px))`,
                }
              : { visibility: "hidden" }
          }
          className="pointer-events-none absolute start-1/2 top-1/2 max-w-none"
        />
        <span
          aria-hidden
          data-testid="crop-guide"
          style={{ borderRadius: "50%" }}
          className="pointer-events-none absolute inset-0 border-2 border-white shadow-[0_0_0_999px_rgba(0,0,0,0.45)]"
        />
      </div>

      <div className="flex items-center gap-3 text-text-2">
        <ZoomOut size={20} aria-hidden className="shrink-0" />
        <RangeInput
          aria-label={t("Zoom")}
          min={1}
          max={AVATAR_MAX_ZOOM}
          step={0.01}
          value={view.zoom}
          disabled={!natural}
          onChange={(event) =>
            update({ ...view, zoom: Number(event.target.value) })
          }
        />
        <ZoomIn size={20} aria-hidden className="shrink-0" />
      </div>

      <p
        role={unreadable || failed ? "alert" : undefined}
        className={
          unreadable || failed
            ? "text-caption text-error"
            : "text-caption text-text-2"
        }
      >
        {unreadable
          ? t("That photo couldn’t be opened. Choose another.")
          : failed
            ? t("Couldn’t prepare your photo. Try again.")
            : t("Drag the photo to move it. Use the slider to zoom.")}
      </p>

      <ButtonGroup fill>
        <Button kind="secondary" onClick={onCancel}>
          {t("Cancel")}
        </Button>
        <Button
          kind="primary"
          loading={busy}
          disabled={!natural || unreadable}
          onClick={() => void choose()}
        >
          {t("Choose")}
        </Button>
      </ButtonGroup>
    </div>
  );
}
