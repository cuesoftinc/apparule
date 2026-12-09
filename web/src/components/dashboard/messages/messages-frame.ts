// The Messages frame: the edge-to-edge split variant of the desktop page
// scaffold (components/dashboard/page-scaffold.tsx), for the inbox beside
// an open chat as the Figma Web Messages master and Instagram's web inbox
// draw it. It keeps the scaffold's 880 split and its title row: every pane
// starts 16 px under the top at md and 24 from lg, and its bar is 56 tall,
// so the Messages title (Title/24, left, 16 in from the pane edge) sits on
// the same centre line as a scaffold page title and the chat's name.
// Lock: e2e/messages-desktop.spec.ts.
export const MESSAGES_SPLIT = 880;

/**
 * One pane at a time (under 880) is a stream like the feed: the card column,
 * 630 wide, centred in the room beside the rail (C121). From 880 the panes
 * sit side by side and take the whole frame.
 */
export const MESSAGES_SINGLE_PANE =
  "md:mx-auto md:w-full md:max-w-[630px] min-[880px]:mx-0 min-[880px]:max-w-none";

export const MESSAGES_FRAME = {
  /** The inbox column beside an open pane, a hairline between them. */
  list: "min-[880px]:w-[340px] min-[880px]:border-r min-[880px]:border-border xl:w-[400px]",
  /** Top inset of every pane (inbox, chat, Group Info). */
  paneTop: "md:pt-4 lg:pt-6",
  /** The 56 px bar each pane opens with from 744. */
  bar: "md:h-14",
  /** The back arrow to the inbox: gone once the inbox sits beside. */
  backToInbox: "min-[880px]:hidden",
} as const;
