"use client";

// The way into the app from a public page: Sign in for a visitor, Open
// Apparule for someone the session restore already knows is signed in. The
// restore is the app-wide one (AuthProvider); nothing here waits on it, so
// until it answers the entry reads Sign in, and /signin sends a signed-in
// visitor on to the dashboard either way.
import type { AnchorHTMLAttributes } from "react";
import { useAuthStatus } from "@/auth/AuthContext";
import { N_ } from "@/i18n/marker";
import { DEFAULT_RETURN_PATH } from "@/lib/return-path";
import { SIGN_IN_PATH } from "@/lib/support";
import { LandingButton } from "./parts";

export function useAccountEntry() {
  const signedIn = useAuthStatus() === "signed_in";
  return signedIn
    ? { label: N_("Open Apparule"), href: DEFAULT_RETURN_PATH }
    : { label: N_("Sign in"), href: SIGN_IN_PATH };
}

/** A plain text link to the entry (the footer's). */
export function AccountLink({ className }: { className?: string }) {
  const { label, href } = useAccountEntry();
  return (
    <a href={href} data-account-entry="" className={className}>
      {label}
    </a>
  );
}

/** The entry as a Landing button (the bar's and the Menu sheet's). */
export function AccountButton({
  variant = "secondary",
  ...rest
}: Omit<
  AnchorHTMLAttributes<HTMLAnchorElement>,
  "href" | "children" | "ref"
> & {
  variant?: "primary" | "secondary" | "ghost";
  size?: "page" | "nav";
}) {
  const { label, href } = useAccountEntry();
  return (
    <LandingButton
      href={href}
      variant={variant}
      data-account-entry=""
      {...rest}
    >
      {label}
    </LandingButton>
  );
}
