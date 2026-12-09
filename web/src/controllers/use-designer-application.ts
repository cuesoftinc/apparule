"use client";

// Become a Designer (B8, C13): brand name, location and link, then the
// designer profile is enabled (POST /designer-profile). The form keeps its
// values on a failure so Try Again resends them.
import { useCallback, useState } from "react";
import { ApiError } from "@/lib/api";
import { designerRepo } from "@/models/repositories/designer-repo";

export type ApplicationPhase = "idle" | "submitting" | "submitted" | "error";

export interface ApplicationInput {
  brandName: string;
  location: string;
  link: string;
}

/** What customers see under the brand name: location and link, one line. */
export function bioFor(input: ApplicationInput): string {
  return [input.location.trim(), input.link.trim()].filter(Boolean).join(" · ");
}

export function useDesignerApplication(onEnabled?: () => Promise<void> | void) {
  const [phase, setPhase] = useState<ApplicationPhase>("idle");
  const [fieldError, setFieldError] = useState<string | null>(null);

  const submit = useCallback(
    async (input: ApplicationInput) => {
      if (!input.brandName.trim()) {
        setFieldError("Brand name is required");
        return;
      }
      setFieldError(null);
      setPhase("submitting");
      try {
        await designerRepo.enable(input.brandName.trim(), bioFor(input));
        await onEnabled?.();
        setPhase("submitted");
      } catch (e) {
        // A profile that already exists reads as sent: the application is in.
        if (e instanceof ApiError && e.status === 409) {
          await onEnabled?.();
          setPhase("submitted");
          return;
        }
        setPhase("error");
      }
    },
    [onEnabled],
  );

  const reset = useCallback(() => setPhase("idle"), []);
  return { phase, fieldError, submit, reset };
}
