"use client";

// Sets the signed-in account's profile country from a screen that needs one
// (the composer prices a look in it), keeping the screen's own form as it is.
import { useCallback, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { accountRepo } from "@/models/repositories/account-repo";

export function useProfileCountry() {
  const { account, replaceAccount } = useAuth();
  const [saving, setSaving] = useState(false);
  const [failed, setFailed] = useState(false);

  const save = useCallback(
    async (country: string) => {
      setSaving(true);
      setFailed(false);
      try {
        const kept = account?.profile_location;
        replaceAccount(
          await accountRepo.updateMe({
            profile_location: {
              city: kept?.city ?? "",
              state: kept?.state ?? "",
              country,
            },
          }),
        );
      } catch {
        setFailed(true);
      } finally {
        setSaving(false);
      }
    },
    [account, replaceAccount],
  );

  return { save, saving, failed };
}
