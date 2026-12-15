import type { Icon as PhosphorGlyph } from "@phosphor-icons/react";
import type { ComponentType, CSSProperties } from "react";

/** Props every icon takes; `size` is px (see the --ap-icon-* tokens). */
export interface IconProps {
  size?: number;
  /** Fill weight, the filled state of a toggling glyph (home, heart, bookmark). */
  filled?: boolean;
  className?: string;
  style?: CSSProperties;
  /** Hidden from assistive tech unless a label is passed. */
  "aria-label"?: string;
  "aria-hidden"?: boolean | "true" | "false";
  "data-testid"?: string;
}

export type IconComponent = ComponentType<IconProps>;

/**
 * One app icon drawn: the Phosphor glyph at regular weight, or fill when `filled`.
 * Called from a component body, never at module load, so the bundler can drop the
 * glyphs a route does not draw (a call at module level keeps every glyph in the page).
 */
export function renderIcon(
  Glyph: PhosphorGlyph,
  name: string,
  { size = 24, filled = false, "aria-label": label, ...rest }: IconProps,
  flipInRtl = false,
) {
  return (
    <Glyph
      {...rest}
      size={size}
      weight={filled ? "fill" : "regular"}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      role={label ? "img" : undefined}
      data-app-icon={name}
      data-app-icon-flip={flipInRtl ? "" : undefined}
    />
  );
}
