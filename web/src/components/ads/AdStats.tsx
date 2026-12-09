"use client";

// Stat tiles (Figma Stat): a small label over a large figure, three across.
import clsx from "clsx";

export function AdStats({
  items,
  className,
}: {
  items: { label: string; value: string }[];
  className?: string;
}) {
  return (
    <dl
      data-testid="ad-stats"
      className={clsx("grid grid-cols-3 gap-2 px-3", className)}
    >
      {items.map((item) => (
        <div key={item.label} className="flex flex-col gap-0.5">
          <dt className="text-caption text-text-2">{item.label}</dt>
          <dd className="tnum font-display text-title-lg font-semibold text-text">
            {item.value}
          </dd>
        </div>
      ))}
    </dl>
  );
}
