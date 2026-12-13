"use client";

// Tabs — design.md §8.2b (as built 2026-07-17): active: first / second ·
// kind: text ("As customer / As designer") / icon (grid `icon/grid-3x3` ·
// saved) · underline indicator.
import { TabList } from "./TabList";
import { Bookmark, Grid3x3 } from "@/components/icons";

export interface TabsProps {
  kind?: "text" | "icon";
  /** Two-item set per the contract. */
  labels?: [string, string];
  active: "first" | "second";
  onChange: (active: "first" | "second") => void;
  className?: string;
}

export function Tabs({
  kind = "text",
  labels = ["As customer", "As designer"],
  active,
  onChange,
  className,
}: TabsProps) {
  const tabs =
    kind === "text"
      ? [
          { key: "first" as const, label: labels[0] },
          { key: "second" as const, label: labels[1] },
        ]
      : [
          {
            key: "first" as const,
            label: <Grid3x3 size={24} />,
            ariaLabel: "Grid",
          },
          {
            key: "second" as const,
            label: <Bookmark size={24} />,
            ariaLabel: "Saved",
          },
        ];

  return (
    <TabList
      tabs={tabs}
      value={active}
      onChange={onChange}
      label={kind === "text" ? "Tabs" : "Grid and Saved"}
      layout="fill"
      indicator="underline"
      className={className}
    />
  );
}
