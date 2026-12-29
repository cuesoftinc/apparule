"use client";

// The upload capture of Figma file A, Web pages 07, as one flow of cards:
// Upload Two Photos, Your Height, Checking Your Photos, then either the
// results on the page, the Fix state (back to the photos with the quality
// rows) or the upload error. Photos stay here while the cards change.
import { useCallback, useEffect, useRef, useState } from "react";
import type { CapturePose, useCapture } from "@/controllers/use-capture";
import type { UnitSystem } from "@/lib/height";
import { CheckingDialog, UploadErrorDialog } from "./CheckingDialogs";
import { HeightStepDialog } from "./HeightDialogs";
import { photoLuma, tooDark } from "@/lib/photo-brightness";
import { acceptableImage } from "./PoseDropzone";
import { UploadPhotosDialog, type PickedPhoto } from "./UploadPhotosDialog";

export type CaptureStage = "photos" | "height" | "checking" | "error" | null;

type Photos = Record<CapturePose, PickedPhoto | null>;
const NONE: Photos = { front: null, side: null };

export function CaptureFlow({
  stage,
  onStageChange,
  capture,
  system,
  onSystemChange,
  initialHeightCm,
  onHeightChosen,
  onEnterManually,
  clientName: clientFullName,
}: {
  /** A designer capturing for a client: the cards name the client. */
  clientName?: string;
  stage: CaptureStage;
  onStageChange: (stage: CaptureStage) => void;
  capture: ReturnType<typeof useCapture>;
  system: UnitSystem;
  onSystemChange: (system: UnitSystem) => void;
  initialHeightCm: number | null;
  onHeightChosen: (cm: number) => void;
  /** Leaves the photos for tape entry, the way past a state that cannot be retried. */
  onEnterManually: () => void;
}) {
  const [photos, setPhotos] = useState<Photos>(NONE);
  const [rejected, setRejected] = useState<Record<CapturePose, boolean>>({
    front: false,
    side: false,
  });
  const [dark, setDark] = useState<Record<CapturePose, boolean>>({
    front: false,
    side: false,
  });
  const photosRef = useRef(photos);
  useEffect(() => {
    photosRef.current = photos;
  });
  const lastHeight = useRef<{
    heightCm: number;
    weightKg: number | null;
  } | null>(null);

  const clearPhotos = useCallback(() => {
    setPhotos((prev) => {
      for (const p of Object.values(prev))
        if (p) URL.revokeObjectURL(p.previewUrl);
      return NONE;
    });
    setRejected({ front: false, side: false });
    setDark({ front: false, side: false });
  }, []);

  const close = () => {
    clearPhotos();
    capture.dismiss();
    onStageChange(null);
  };

  const pick = (pose: CapturePose, file: File) => {
    if (!acceptableImage(file)) {
      setRejected((prev) => ({ ...prev, [pose]: true }));
      return;
    }
    setRejected((prev) => ({ ...prev, [pose]: false }));
    setDark((prev) => ({ ...prev, [pose]: false }));
    setPhotos((prev) => {
      if (prev[pose]) URL.revokeObjectURL(prev[pose]!.previewUrl);
      return {
        ...prev,
        [pose]: { file, previewUrl: URL.createObjectURL(file) },
      };
    });
    // Re-picking a failing pose clears its error: the retry re-enters that
    // pose only and an accepted pose's file is kept (flows/vault.md §1).
    capture.repick(pose);
    // A photo the service would refuse is taken back once decoded: the tile
    // names the reason and asks for another.
    void photoLuma(file).then((luma) => {
      if (luma === null || !tooDark(luma)) return;
      const current = photosRef.current[pose];
      if (current?.file !== file) return;
      URL.revokeObjectURL(current.previewUrl);
      setPhotos((prev) => ({ ...prev, [pose]: null }));
      setDark((prev) => ({ ...prev, [pose]: true }));
    });
  };

  const remove = (pose: CapturePose) => {
    setPhotos((prev) => {
      if (prev[pose]) URL.revokeObjectURL(prev[pose]!.previewUrl);
      return { ...prev, [pose]: null };
    });
    setRejected((prev) => ({ ...prev, [pose]: false }));
    setDark((prev) => ({ ...prev, [pose]: false }));
  };

  const measure = (heightCm: number, weightKg: number | null) => {
    const { front, side } = photos;
    if (!front || !side) return;
    lastHeight.current = { heightCm, weightKg };
    onStageChange("checking");
    void capture
      .upload(front.file, side.file, heightCm, weightKg)
      .then((outcome) => {
        if (outcome === "results") {
          clearPhotos();
          onStageChange(null);
        } else if (outcome === "qc") {
          onStageChange("photos");
        } else {
          onStageChange("error");
        }
      });
  };

  const clientName = clientFullName?.trim().split(/\s+/)[0] || undefined;
  const failedPoses = capture.qcFailure?.poses ?? [];
  const shown: Photos = {
    front: failedPoses.includes("front") ? null : photos.front,
    side: failedPoses.includes("side") ? null : photos.side,
  };

  return (
    <>
      <UploadPhotosDialog
        clientName={clientName}
        open={stage === "photos"}
        onOpenChange={(open) => (open ? undefined : close())}
        photos={shown}
        rejected={rejected}
        dark={dark}
        qcFailure={capture.qcFailure}
        onFile={pick}
        onRemove={remove}
        onMeasure={() => onStageChange("height")}
        onEnterManually={() => {
          close();
          onEnterManually();
        }}
      />
      <HeightStepDialog
        who={clientName}
        open={stage === "height"}
        onBack={() => onStageChange("photos")}
        onOpenChange={(open) => (open ? undefined : close())}
        system={system}
        onSystemChange={onSystemChange}
        initialCm={initialHeightCm}
        onContinue={(cm, weightKg) => {
          onHeightChosen(cm);
          measure(cm, weightKg);
        }}
      />
      <CheckingDialog
        open={stage === "checking"}
        onOpenChange={(open) => (open ? undefined : close())}
        who={clientName}
        previewUrl={capture.previewUrl}
        safetyStarting={capture.safetyStarting}
      />
      <UploadErrorDialog
        open={stage === "error"}
        onOpenChange={(open) => (open ? undefined : close())}
        who={clientName}
        problem={capture.problem ?? { kind: "network" }}
        onEnterManually={() => {
          close();
          onEnterManually();
        }}
        onRetry={() => {
          if (lastHeight.current !== null)
            measure(lastHeight.current.heightCm, lastHeight.current.weightKg);
          else onStageChange("photos");
        }}
      />
    </>
  );
}
