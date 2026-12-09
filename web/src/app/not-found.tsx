// Branded 404 — before this the router fell through to Next's default
// error shell (system QA finding: off-brand, no tokens, no way home).
// Same anatomy as the EmptyState masters: icon · one-line · one CTA; the CTA
// takes a signed-in visitor back to the feed, anyone else to the landing.
import { Compass } from "lucide-react";
import { AppHomeLink } from "@/components/auth/AppHomeLink";
import { AuthFrame } from "@/components/auth/AuthFrame";
import { BrandWordmark } from "@/components/ui/BrandWordmark";

export default function NotFound() {
  return (
    <AuthFrame>
      <div className="flex flex-col items-center gap-4 text-center">
        <BrandWordmark className="block h-7 w-auto" />
        <span className="grid size-14 place-items-center rounded-pill border border-border text-text-2">
          <Compass size={28} aria-hidden />
        </span>
        <h1 className="text-body-lg font-semibold text-text">
          This page doesn&apos;t exist
        </h1>
        <p className="max-w-sm text-body text-text-2">
          The link may be old, or the outfit may have been taken down.
        </p>
        <AppHomeLink className="inline-flex h-12 items-center justify-center whitespace-nowrap rounded-card bg-accent px-4 text-[15px] font-bold text-on-accent transition-[background-color,transform] duration-120 ease-standard hover:bg-accent-pressed active:scale-[0.98] active:bg-accent-pressed motion-reduce:transition-none motion-reduce:active:scale-100">
          Back to Apparule
        </AppHomeLink>
      </div>
    </AuthFrame>
  );
}
