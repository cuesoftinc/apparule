// The Try On screen's frame, shared by the loaded screen and its skeleton so
// nothing moves when the content arrives (R35): stage left, controls right
// from 1024, stacked below; the stage is the viewer's 520 px card.
import type { ReactNode } from "react";
import clsx from "clsx";

export const TRY_ON_GRID =
  "grid grid-cols-1 gap-6 lg:grid-cols-[minmax(0,1fr)_380px] lg:items-start";

export const TRY_ON_STAGE_HEIGHT = "h-[520px]";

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
