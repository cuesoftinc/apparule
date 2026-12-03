"use client";

// AppleAuthButton — "Continue with Apple", same chrome and states as the
// Google button (default / pressed / loading / disabled). Without TEST_MODE
// it hands the browser to the API's Apple flow and /auth/callback finishes
// sign-in on return; under TEST_MODE it resolves the mock account.
import { useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import { AppleMark } from "@/components/icons/AppleMark";
import { Spinner } from "@/components/ui/Spinner";

export interface AppleAuthButtonProps {
  disabled?: boolean;
  /** Route pushed after a successful sign-in. */
  redirectTo?: string;
  className?: string;
}

export function AppleAuthButton({
  disabled = false,
  redirectTo = "/dashboard",
  className,
}: AppleAuthButtonProps) {
  const router = useRouter();
  const { signInWithApple } = useAuth();
  const [loading, setLoading] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);

  async function handleClick() {
    if (loading || disabled) return;
    setLoading(true);
    setNotice(null);
    const result = await signInWithApple();
    if (result.ok) {
      router.push(redirectTo);
      return; // keep the loading state through the navigation
    }
    if (result.code === "redirecting") {
      return; // keep the loading state through the navigation
    }
    setLoading(false);
    setNotice(result.message);
  }

  return (
    <div className={clsx("flex flex-col items-stretch gap-2", className)}>
      <button
        type="button"
        onClick={handleClick}
        disabled={disabled || loading}
        aria-busy={loading}
        className={clsx(
          "flex h-12 cursor-pointer items-center justify-center gap-3 rounded-card border border-border bg-bg-elev px-6",
          "text-body font-semibold text-text",
          "transition-transform duration-120 ease-standard",
          "enabled:hover:bg-[rgba(128,128,128,0.08)]",
          "enabled:active:scale-[0.98] enabled:active:bg-[rgba(128,128,128,0.18)]",
          "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start",
          "disabled:cursor-not-allowed disabled:opacity-40",
          "motion-reduce:transition-none motion-reduce:active:scale-100",
        )}
      >
        <AppleMark size={18} />
        {loading ? (
          <Spinner size={20} kind="neutral" />
        ) : (
          <span>Continue with Apple</span>
        )}
      </button>
      {notice ? (
        <p role="status" className="text-center text-caption text-text-2">
          {notice}
        </p>
      ) : null}
    </div>
  );
}
