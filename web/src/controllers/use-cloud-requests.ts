"use client";

// The requester's side of Apparule Cloud: the person's own instance requests
// and a new request. A refusal for missing consent is a state of its own, not
// an error: the page then points at Privacy and Consent.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import type { InstanceRequest } from "@/models";
import { cloudRepo } from "@/models/repositories/cloud-repo";
import { afterConsent } from "@/models/repositories/consent";

/** How a request attempt ended. */
export type RequestOutcome = "sent" | "consent_required" | "failed";

export function useCloudRequests() {
  const [requests, setRequests] = useState<InstanceRequest[]>([]);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState(false);
  const [consentRequired, setConsentRequired] = useState(false);
  const [sending, setSending] = useState(false);

  const load = useCallback(
    () =>
      cloudRepo.mine().then(
        (page) => {
          setRequests(page.items);
          setError(false);
          setLoading(false);
        },
        () => {
          setError(true);
          setLoading(false);
        },
      ),
    [],
  );

  useEffect(() => {
    void load();
  }, [load]);

  const reload = useCallback(() => {
    setLoading(true);
    return load();
  }, [load]);

  /** Files a request; the new one leads the list. Never rejects. */
  const request = useCallback(
    async (notes: string): Promise<RequestOutcome> => {
      setSending(true);
      try {
        const created = await afterConsent(() => cloudRepo.request(notes));
        setConsentRequired(false);
        setRequests((current) => [created, ...current]);
        return "sent";
      } catch (e) {
        if (e instanceof ApiError && e.code === "consent_required") {
          setConsentRequired(true);
          return "consent_required";
        }
        return "failed";
      } finally {
        setSending(false);
      }
    },
    [],
  );

  return {
    requests,
    loading,
    error,
    consentRequired,
    sending,
    reload,
    request,
  };
}
