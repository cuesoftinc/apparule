// Room kept between the walker's box and the stage caption's text, so her hem and shoes never meet a letter.
import { WALKER_BODY, WALKER_SOLE_EXCESS } from "./walker-feet";

/** Least gap, px, between the walker's figure (any frame of the loop) and any box of the caption's text. */
export const CAPTION_GAP_PX = 24;
/** Gap the layout aims for: a pixel more than the least, for edge anti-aliasing. */
export const CAPTION_GAP_AIM_PX = CAPTION_GAP_PX + 1;
/** Widest the caption goes from lg: px or share of the viewport width (the `lg:max-w-` class in the component writes both). */
export const CAPTION_MAX_PX = 600;
export const CAPTION_MAX_VW = 44;

/** Px from the walker box's left edge to the figure's leftmost pixel of the loop. */
function bodyLeftInBox(boxWidth: number): number {
  return (WALKER_BODY.left / 100) * boxWidth;
}

/** From lg the caption stands left of her: the width it may take (px) so its right edge is `CAPTION_GAP_AIM_PX` left of the figure's left edge, with the box's centre at `centreX` px of the stage and the caption's left edge at `captionLeft` px. */
export function captionRoom(
  centreX: number,
  boxWidth: number,
  captionLeft: number,
): number {
  return Math.floor(
    centreX -
      boxWidth / 2 +
      bodyLeftInBox(boxWidth) -
      CAPTION_GAP_AIM_PX -
      captionLeft,
  );
}

/** Custom property on a caption that carries the room (px) the layout leaves it from lg; its max-width is the cap, the viewport share and this. */
export const CAPTION_ROOM_VAR = "--cap-room";

/** The caption rides up by this many px per slide of scroll (`-d * 40`, d slides from its own), and is fully shown while d is within `CAPTION_SHOWN` of 0. */
export const CAPTION_PARALLAX_PX = 40;
export const CAPTION_SHOWN = 0.34;

/** Below lg the caption sits under her: px her lowest sole of the loop reaches below the sole line the box is laid out on, for a box `boxHeight` px tall. */
export function soleReach(boxHeight: number): number {
  return (WALKER_SOLE_EXCESS / 100) * boxHeight;
}

/** Room kept between the sole line and the caption's top below lg: the gap and a pixel of anti-aliasing, the loop's lowest sole, and the caption's rise over its shown window. */
export function captionClearance(boxHeight: number): number {
  return (
    CAPTION_GAP_AIM_PX +
    soleReach(boxHeight) +
    CAPTION_SHOWN * CAPTION_PARALLAX_PX
  );
}
