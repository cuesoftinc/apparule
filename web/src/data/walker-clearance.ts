// Room kept between the walker's figure and the edges of the stage and the stage's pills, so she is never cut by the viewport or crowds the progress counter.
import { CAPTION_GAP_PX } from "./caption-clearance";
import { WALKER_BODY } from "./walker-feet";

/** Least gap, px, between the walker's figure and each side of the stage (the viewport's sides: the stage is full width). */
export const EDGE_MARGIN_PX = 8;

/** Range, as percent of the stage's width, the walker box's centre may take so the loop's figure box stays `EDGE_MARGIN_PX` inside both sides, for a box `boxWidth` px wide on a stage `stageWidth` px wide. */
export function walkerXRange(
  stageWidth: number,
  boxWidth: number,
): { min: number; max: number } {
  const left = ((WALKER_BODY.left - 50) / 100) * boxWidth;
  const right = ((WALKER_BODY.right - 50) / 100) * boxWidth;
  return {
    min: ((EDGE_MARGIN_PX - left) / stageWidth) * 100,
    max: ((stageWidth - EDGE_MARGIN_PX - right) / stageWidth) * 100,
  };
}

export interface Rect {
  left: number;
  top: number;
  right: number;
  bottom: number;
}

/** Gap, px, the figure keeps from the stage's progress and label pills. */
export const PILL_GAP_PX = CAPTION_GAP_PX;

/** The figure's box in the loop (`WALKER_BODY`) for a walker box at `box`. */
export function figureRect(box: Rect): Rect {
  const w = box.right - box.left;
  const h = box.bottom - box.top;
  return {
    left: box.left + (WALKER_BODY.left / 100) * w,
    right: box.left + (WALKER_BODY.right / 100) * w,
    top: box.top + (WALKER_BODY.top / 100) * h,
    bottom: box.top + (WALKER_BODY.bottom / 100) * h,
  };
}

/** Px to lift the figure so each pill below its top is at least `PILL_GAP_PX` away, straight-line: the room needed above a pill shrinks as the figure's side clears it (a quarter circle of radius the gap), so the lift is continuous in the figure's x. A pill that starts above the figure's top (a phone's, at the stage's top) takes none. */
export function pillLift(figure: Rect, pills: readonly Rect[]): number {
  let lift = 0;
  for (const pill of pills) {
    if (pill.top <= figure.top) continue;
    const dx = Math.max(0, pill.left - figure.right, figure.left - pill.right);
    if (dx >= PILL_GAP_PX) continue;
    const room = Math.sqrt(PILL_GAP_PX * PILL_GAP_PX - dx * dx);
    lift = Math.max(lift, figure.bottom - (pill.top - room));
  }
  return Math.max(0, lift);
}
