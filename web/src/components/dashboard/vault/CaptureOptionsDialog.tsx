"use client";

// Figma file A, Web pages 07 "Take Measurements": upload two photos or type
// the values; guided capture stays in the app (M-12, upload-only on the web).
import { Pressable } from "@/components/ui/Pressable";
import {
  ChevronRight,
  ImageUp,
  Info,
  Ruler,
  type IconComponent,
} from "@/components/icons";
import { useCapability } from "@/controllers/use-capabilities";
import { CAPABILITY_COPY } from "@/models/entities/capabilities";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { Sheet } from "@/components/ui/Sheet";

export type CaptureMode = "photo-upload" | "manual-entry";

/** Each way in has its own glyph: photos to upload, a tape to measure. */
const OPTIONS: {
  mode: CaptureMode;
  title: string;
  detail: string;
  icon: IconComponent;
}[] = [
  {
    mode: "photo-upload",
    title: N_("Upload Two Photos"),
    detail: N_("A front and a side photo, checked before we measure"),
    icon: ImageUp,
  },
  {
    mode: "manual-entry",
    title: N_("Enter Manually"),
    detail: N_("Type your measurements with a tape measure"),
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
  const t = useT();
  // Photos are stored only through the upload gate: where the deployment
  // runs none, the photo option is not drawn and tape entry stays.
  const uploads = useCapability("uploads_images");
  const options = OPTIONS.filter(
    (option) => uploads || option.mode !== "photo-upload",
  );
  return (
    <Sheet
      centered
      bare
      open={open}
      onOpenChange={onOpenChange}
      title={t("Take Measurements")}
      testId="capture-options-dialog"
    >
      {uploads ? null : (
        <div
          role="status"
          data-testid="capture-uploads-unavailable"
          className="mx-4 mt-3 flex flex-col gap-1 rounded-card bg-border/30 px-page py-3"
        >
          <span className="text-body font-semibold text-text">
            {CAPABILITY_COPY.uploads_images.title}
          </span>
          <span className="text-caption text-text-2">
            {CAPABILITY_COPY.uploads_images.body}
          </span>
        </div>
      )}
      <ul className="flex flex-col px-page py-2">
        {options.map((option) => (
          <li key={option.mode}>
            <Pressable
              type="button"
              onClick={() => onPick(option.mode)}
              data-testid={`capture-option-${option.mode}`}
              className="flex w-full cursor-pointer items-center gap-4 rounded-card px-2 py-3 text-start transition-colors duration-120 ease-standard hover:bg-border/30 active:bg-border/50 motion-reduce:transition-none"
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
            </Pressable>
          </li>
        ))}
      </ul>
      {uploads ? (
        <div
          data-testid="capture-options-note"
          className="mx-4 mb-4 flex items-center gap-3 px-2 pb-2 pt-2"
        >
          <Info size={22} aria-hidden className="shrink-0 text-accent-start" />
          <p className="text-body font-semibold text-text">
            {t("For the best fit, use guided capture in the Apparule app.")}
          </p>
        </div>
      ) : null}
    </Sheet>
  );
}
