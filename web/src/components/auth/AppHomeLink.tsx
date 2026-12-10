"use client";

// The way home from the 404 and the error page: a signed-in visitor goes
// back to their feed, anyone else to the landing page. A tap while the
// session is still being restored waits for it, then goes to the right one.
import { useEffect, useState, type MouseEvent, type ReactNode } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { useAuth } from "@/auth/AuthContext";

export function AppHomeLink({
  children,
  className,
}: {
  children: ReactNode;
  className?: string;
}) {
  const { status } = useAuth();
  const router = useRouter();
  const [waiting, setWaiting] = useState(false);
  const href = status === "signed_in" ? "/dashboard" : "/";

  useEffect(() => {
    if (waiting && status !== "loading") router.push(href);
  }, [waiting, status, href, router]);

  const onClick = (event: MouseEvent<HTMLAnchorElement>) => {
    if (status !== "loading") return;
    event.preventDefault();
    setWaiting(true);
  };

  return (
    <Link
      href={href}
      onClick={onClick}
      aria-busy={waiting || undefined}
      className={className}
    >
      {children}
    </Link>
  );
}
