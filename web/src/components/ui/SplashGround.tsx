// SplashGround — an initial load or hand-off screen (restore in flight, a
// redirect, a sign-in callback): the logo on its ground, never a spinner.
import clsx from "clsx";
import { BrandWordmark } from "./BrandWordmark";

export function SplashGround({
  label,
  className,
  testId,
}: {
  /** What the screen is waiting on, read out to assistive tech. */
  label: string;
  className?: string;
  testId?: string;
}) {
  return (
    <div
      role="status"
      aria-busy="true"
      data-testid={testId}
      className={clsx(
        "flex min-h-dvh w-full flex-1 items-center justify-center bg-bg",
        className,
      )}
    >
      <BrandWordmark className="h-7 w-auto" />
      <span className="sr-only">{label}</span>
    </div>
  );
}
