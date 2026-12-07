"use client";

// The way home from a page that is not the app's (the 404): a signed-in
// visitor goes back to their feed, anyone else to the landing page.
import type { ReactNode } from "react";
import Link from "next/link";
import { useAuth } from "@/auth/AuthContext";

export function AppHomeLink({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  const { status } = useAuth();
  return (
    <Link
      href={status === "signed_in" ? "/dashboard" : "/"}
      className={className}
    >
      {children}
    </Link>
  );
}
