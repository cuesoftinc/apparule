import { Children, type CSSProperties, type ReactNode } from "react";
import { SnapRow } from "../SnapRow";

// A row of devices (spec C85 §1.7): side by side on the band's device gap
// (48, 40 or 16), centred, every device one size and on one top; the
// geometry guard reads it as the `[data-row="devices"]`. At desktop a device
// in a row is min(300, (span − gaps) / n) wide, never under 260, so a pair
// fits the columns it is given; where the devices are wider than the row it
// is a snap row: the first device rests on the margin, the next peeks, and
// Page Dots under it show which one rests.
export function DeviceRow({
  labelledBy,
  children,
  className,
}: {
  /** The id of the section heading that names the row while it scrolls. */
  labelledBy: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <div
      data-device-row=""
      className={className}
      style={{ "--ln-row-n": Children.count(children) } as CSSProperties}
    >
      <SnapRow labelledBy={labelledBy} centred row="devices" dots>
        {children}
      </SnapRow>
    </div>
  );
}
