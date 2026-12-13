"use client";

// Web Page Header for the console: a back control, a centred title and one
// optional action on the right (Receipts, End).
import { Pressable } from "@/components/ui/Pressable";
import Link from "next/link";
import type { ReactNode } from "react";

const ACTION =
  "cursor-pointer rounded-card px-2 py-1 text-body font-semibold text-accent-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none md:-me-2";

export function AdsHeaderAction({
  href,
  onClick,
  children,
}: {
  href?: string;
  onClick?: () => void;
  children: ReactNode;
}) {
  if (href) {
    return (
      <Link href={href} className={ACTION}>
        {children}
      </Link>
    );
  }
  return (
    <Pressable type="button" onClick={onClick} className={ACTION}>
      {children}
    </Pressable>
  );
}
