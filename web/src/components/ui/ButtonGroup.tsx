// ButtonGroup — the one way to lay out several actions: a single row, the
// filled primary first, outline secondaries beside it, never stacked. A group
// that cannot fit moves its extras into a More menu (MoreMenu). Buttons in a
// group share one size (check:ui-standard fails on a mixed group).
import { type ReactNode } from "react";
import clsx from "clsx";

export interface ButtonGroupProps {
  children: ReactNode;
  className?: string;
  /** `fill` spreads the buttons across the row; default packs them at the start. */
  fill?: boolean;
}

export function ButtonGroup({ children, className, fill }: ButtonGroupProps) {
  return (
    <div
      role="group"
      data-button-group=""
      className={clsx(
        "flex flex-nowrap items-center gap-2",
        fill && "[&>button]:flex-1",
        className,
      )}
    >
      {children}
    </div>
  );
}
