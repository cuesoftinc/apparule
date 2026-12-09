// The Try On screen's frame, shared by the loaded screen and its skeleton so
// nothing moves when the content arrives (R35): stage left, controls right
// from 1024, stacked below; the stage is the viewer's 520 px card.
import type { ReactNode } from "react";
import clsx from "clsx";

export const TRY_ON_GRID =
  "grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_380px] lg:items-start";

export const TRY_ON_STAGE_HEIGHT = "h-[520px]";

/** The Photo tab's picture box: the look's 4:5 portrait, 416 x 520 at its widest, as tall as the 3D stage. */
export const TRY_ON_PHOTO_BOX = "aspect-[4/5] w-full max-w-[416px]";

/** The lines under the picture, reserved so a loaded or loading panel is the same height. */
export const TRY_ON_PHOTO_FOOT = "min-h-[84px]";

export function TryOnLayout({
  stage,
  controls,
  className,
}: {
  stage: ReactNode;
  controls: ReactNode;
  className?: string;
}) {
  return (
    <div data-testid="try-on-layout" className={clsx(TRY_ON_GRID, className)}>
      <div data-slot="stage" className="min-w-0">
        {stage}
      </div>
      <div data-slot="controls" className="flex min-w-0 flex-col gap-6">
        {controls}
      </div>
    </div>
  );
}
