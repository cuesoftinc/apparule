// The icons the first load of a route draws: the root layout (the toast), the root error and not-found pages, and the
// home page (a story ring, the post action row). Those files import from here and never from the whole icon set in
// glyphs.tsx (scripts/check-first-load.mjs). glyphs.tsx re-exports these, so "@/components/icons" still has them all.
import { CheckIcon } from "@phosphor-icons/react/dist/ssr/Check";
import { BellIcon } from "@phosphor-icons/react/dist/ssr/Bell";
import { CompassIcon } from "@phosphor-icons/react/dist/ssr/Compass";
import { WarningCircleIcon } from "@phosphor-icons/react/dist/ssr/WarningCircle";
import { WarningIcon } from "@phosphor-icons/react/dist/ssr/Warning";
import { HeartIcon } from "@phosphor-icons/react/dist/ssr/Heart";
import { ChatCircleIcon } from "@phosphor-icons/react/dist/ssr/ChatCircle";
import { RepeatIcon } from "@phosphor-icons/react/dist/ssr/Repeat";
import { PaperPlaneTiltIcon } from "@phosphor-icons/react/dist/ssr/PaperPlaneTilt";
import { PlusIcon } from "@phosphor-icons/react/dist/ssr/Plus";
import { renderIcon, type IconComponent } from "./Icon";

export const AlertTriangle: IconComponent = (props) =>
  renderIcon(WarningIcon, "AlertTriangle", props);
export const Bell: IconComponent = (props) =>
  renderIcon(BellIcon, "Bell", props);
export const Check: IconComponent = (props) =>
  renderIcon(CheckIcon, "Check", props);
export const CircleAlert: IconComponent = (props) =>
  renderIcon(WarningCircleIcon, "CircleAlert", props);
export const Compass: IconComponent = (props) =>
  renderIcon(CompassIcon, "Compass", props);
export const Heart: IconComponent = (props) =>
  renderIcon(HeartIcon, "Heart", props);
export const MessageCircle: IconComponent = (props) =>
  renderIcon(ChatCircleIcon, "MessageCircle", props);
export const Repeat2: IconComponent = (props) =>
  renderIcon(RepeatIcon, "Repeat2", props);
export const Send: IconComponent = (props) =>
  renderIcon(PaperPlaneTiltIcon, "Send", props);
export const Plus: IconComponent = (props) =>
  renderIcon(PlusIcon, "Plus", props);
