"use client";

// Figma file A, Web pages 07 "Take Measurements": upload two photos or type
// the values; guided capture stays in the app (M-12, upload-only on the web).
import {
  ChevronRight,
  ImageUp,
  Info,
  Ruler,
  type LucideIcon,
} from "lucide-react";
import { VaultDialog } from "./VaultDialog";

export type CaptureMode = "photo-upload" | "manual-entry";

/** Each way in has its own glyph: photos to upload, a tape to measure. */
const OPTIONS: {
  mode: CaptureMode;
  title: string;
  detail: string;
  icon: LucideIcon;
}[] = [
  {
    mode: "photo-upload",
    title: "Upload Two Photos",
    detail: "A front and a side photo, checked before we measure",
    icon: ImageUp,
  },
  {
    mode: "manual-entry",
    title: "Enter Manually",
    detail: "Type your measurements with a tape measure",
    icon: Ruler,
  },
];

export function CaptureOptionsDialog({
  open,
  onOpenChange,
  onPick,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  onPick: (mode: CaptureMode) => void;
}) {
  return (
    <VaultDialog
      open={open}
      onOpenChange={onOpenChange}
      title="Take Measurements"
      testId="capture-options-dialog"
    >
      <ul className="flex flex-col px-4 py-2">
        {OPTIONS.map((option) => (
          <li key={option.mode}>
            <button
              type="button"
              onClick={() => onPick(option.mode)}
              data-testid={`capture-option-${option.mode}`}
              className="flex w-full cursor-pointer items-center gap-4 rounded-card px-2 py-3 text-left transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none"
            >
              <option.icon
                size={24}
                aria-hidden
                className="shrink-0 text-text"
              />
              <span className="flex min-w-0 flex-1 flex-col">
                <span className="text-body font-medium text-text">
                  {option.title}
                </span>
                <span className="text-caption text-text-2">
                  {option.detail}
                </span>
              </span>
              <ChevronRight
                size={20}
                aria-hidden
                className="shrink-0 text-text-2"
              />
            </button>
          </li>
        ))}
      </ul>
      <div
        data-testid="capture-options-note"
        className="mx-4 mb-4 flex items-center gap-3 px-2 pb-2 pt-2"
      >
        <Info size={22} aria-hidden className="shrink-0 text-accent-start" />
        <p className="text-body font-semibold text-text">
          For the best fit, use guided capture in the Apparule app.
        </p>
      </div>
    </VaultDialog>
  );
}
