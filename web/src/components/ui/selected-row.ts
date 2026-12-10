// The open item of a list beside its pane (Orders, Ads Manager, Settings),
// from 880: one look for every list. The row or card bleeds 16 px past the
// content edge with a 16 px inset (its picture or icon on the edge) and 16 px
// corners, tinted with the accent tint; it stays a link, so hover and press
// lay the app's hover and pressed overlays over the tint.
export const SELECTED_ROW =
  "min-[880px]:rounded-2xl min-[880px]:bg-accent-tint min-[880px]:hover:bg-accent-tint min-[880px]:active:bg-accent-tint min-[880px]:hover:bg-[image:linear-gradient(var(--color-hover),var(--color-hover))] min-[880px]:active:bg-[image:linear-gradient(var(--color-pressed),var(--color-pressed))]";
