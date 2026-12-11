import type { Icon as PhosphorGlyph } from "@phosphor-icons/react";
import type { ComponentType, CSSProperties } from "react";

/** Props every icon takes; `size` is px (tokens --ap-icon-sm 20, md 24, lg 28, xl 32). */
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

/** One app icon: the Phosphor glyph at regular weight, or fill when `filled`. */
export function defineIcon(
  Glyph: PhosphorGlyph,
  name: string,
  flipInRtl = false,
): IconComponent {
  function AppIcon({
    size = 24,
    filled = false,
    "aria-label": label,
    ...rest
  }: IconProps) {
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
  AppIcon.displayName = name;
  return AppIcon;
}
