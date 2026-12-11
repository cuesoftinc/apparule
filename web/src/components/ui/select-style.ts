import clsx from "clsx";

/** The closed field of a Select, plain or searchable. */
export function selectTriggerClass(
  size: "default" | "compact",
  error: boolean,
): string {
  return clsx(
    // Figma form-kit frame (74:801): 14px value, 1.5px error border,
    // 2px accent focus, 40% disabled.
    "flex items-center justify-between gap-2 rounded-card bg-bg-elev text-text",
    size === "compact" ? "h-8 px-2 text-caption" : "h-11 px-3 text-body",
    "cursor-pointer disabled:cursor-not-allowed",
    "transition-colors duration-120 ease-standard motion-reduce:transition-none",
    "data-[placeholder]:text-text-2 disabled:opacity-40",
    error
      ? "border-[1.5px] border-error"
      : "border border-border focus:border-2 focus:border-accent-start",
  );
}
