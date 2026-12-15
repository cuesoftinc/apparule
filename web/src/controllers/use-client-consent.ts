"use client";

// The shop customer's page behind the consent link: read it, then agree,
// decline or withdraw from the same link.
import { useCallback, useEffect, useState } from "react";
import { ApiError } from "@/lib/api";
import type {
  ClientConsentLink,
  ConsentAgeBand,
} from "@/models/entities/client-book";
import { clientsRepo } from "@/models/repositories/clients-repo";
import { tNow } from "@/i18n/marker";

export type ClientConsentPageState =
  | { kind: "loading" }
  | { kind: "ready"; link: ClientConsentLink }
  | { kind: "invalid" }
  | { kind: "failed" };

export type ConsentAnswer =
  | {
      decision: "agree" | "decline";
      ageBand: ConsentAgeBand;
      byParent: boolean;
    }
  | { decision: "withdraw" };

export function useClientConsent(token: string) {
  const [page, setPage] = useState<ClientConsentPageState>({ kind: "loading" });
  const [deciding, setDeciding] = useState<ConsentAnswer["decision"] | null>(
    null,
  );
  const [error, setError] = useState<string | null>(null);

  const read = useCallback(
    (): Promise<ClientConsentPageState> =>
      token
        ? clientsRepo.consentLink(token).then(
            (link): ClientConsentPageState => ({ kind: "ready", link }),
            (e): ClientConsentPageState =>
              e instanceof ApiError && e.status === 404
                ? { kind: "invalid" }
                : { kind: "failed" },
          )
        : Promise.resolve({ kind: "invalid" }),
    [token],
  );

  useEffect(() => {
    let live = true;
    void read().then((next) => {
      if (live) setPage(next);
    });
    return () => {
      live = false;
    };
  }, [read]);

  const reload = useCallback(async () => {
    setPage({ kind: "loading" });
    setPage(await read());
  }, [read]);

  const decide = useCallback(
    async (answer: ConsentAnswer, textVersion: string) => {
      setDeciding(answer.decision);
      setError(null);
      try {
        const link = await clientsRepo.decideConsent(
          token,
          answer.decision === "withdraw"
            ? { decision: "withdraw" }
            : {
                decision: answer.decision,
                text_version: textVersion,
                age_band: answer.ageBand,
                answered_by: answer.byParent ? "parent" : "self",
              },
        );
        setPage({ kind: "ready", link });
      } catch (e) {
        if (e instanceof ApiError && e.code === "consent_text_changed") {
          setError(
            tNow(
              "The text changed while you were reading. Reload the page and read it again.",
            ),
          );
        } else if (
          e instanceof ApiError &&
          (e.code === "consent_already_decided" ||
            e.code === "consent_link_expired" ||
            e.code === "consent_not_granted")
        ) {
          // The link moved on (answered elsewhere, ran out): show where it stands now.
          setPage(await read());
        } else {
          setError(tNow("Couldn’t save your answer — try again."));
        }
      } finally {
        setDeciding(null);
      }
    },
    [token, read],
  );

  return { page, deciding, error, decide, reload };
}
