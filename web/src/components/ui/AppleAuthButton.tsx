"use client";

// AppleAuthButton — "Continue with Apple", the Google button's size, radius
// and states (default / pressed / loading / disabled) in Apple's colours.
// Apple's Human Interface Guidelines for a custom Sign in with Apple button:
// an approved title ("Continue with Apple"), the Apple logo before it, a white
// fill with black logo and title in both themes (the white style, outlined in
// black on a light page, where the outline vanishes against a dark one), and
// 24px side margins, far over the 10%-of-height minimum. Without TEST_MODE
// it hands the browser to the API's Apple flow and /auth/callback finishes
// sign-in on return; under TEST_MODE it resolves the mock account.
import { Pressable } from "./Pressable";
import { useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { useAuth } from "@/auth/AuthContext";
import { rememberReturnPath, safeReturnPath } from "@/lib/return-path";
import { AppleMark } from "@/components/icons/AppleMark";
import { Spinner } from "@/components/ui/Spinner";
import { useT } from "@/i18n/I18nProvider";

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
  const t = useT();
  const router = useRouter();
  const { signInWithApple } = useAuth();
  const [loading, setLoading] = useState(false);
  const [notice, setNotice] = useState<string | null>(null);

  async function handleClick() {
    if (loading || disabled) return;
    setLoading(true);
    setNotice(null);
    rememberReturnPath(redirectTo);
    const result = await signInWithApple();
    if (result.ok) {
      router.push(safeReturnPath(redirectTo));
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
      <Pressable
        type="button"
        onClick={handleClick}
        disabled={disabled || loading}
        aria-busy={loading}
        className={clsx(
          "flex h-12 cursor-pointer items-center justify-center gap-3 rounded-card border border-black bg-white px-6",
          "text-body font-semibold text-black",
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
          <Spinner size={20} kind="neutral" className="[--ap-text-2:black]" />
        ) : (
          <span>{t("Continue with Apple")}</span>
        )}
      </Pressable>
      {notice ? (
        <p role="status" className="text-center text-caption text-text-2">
          {notice}
        </p>
      ) : null}
    </div>
  );
}
