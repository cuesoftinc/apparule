"use client";

// The only screen of a held account (13 to 17, no parent's approval yet):
// Parent Approval on its own, with Help, Log Out and Delete Account, in the
// age step's frame. The API refuses everything else for it, so nothing of the
// app is mounted behind it. It reads the account and the parent approval
// notices again whenever the tab comes back to the front, and a new notice
// reads the account, so an approval lets the account in at once.
import { useCallback, useEffect, useState } from "react";
import { useAuth } from "@/auth/AuthContext";
import { BrandWordmark } from "@/components/ui/BrandWordmark";
import { ParentApprovalView } from "@/components/dashboard/settings/ParentApprovalPane";
import { DeleteAccountView } from "@/components/dashboard/settings/DeleteAccountPane";
import { accountRepo } from "@/models/repositories/account-repo";

export function ParentHold() {
  const { account, refreshAccount } = useAuth();
  const [deleting, setDeleting] = useState<"review" | "busy" | null>(null);
  const reload = useCallback(() => void refreshAccount(), [refreshAccount]);

  useEffect(() => {
    const onFront = () => {
      if (document.visibilityState === "visible") reload();
    };
    window.addEventListener("focus", onFront);
    document.addEventListener("visibilitychange", onFront);
    return () => {
      window.removeEventListener("focus", onFront);
      document.removeEventListener("visibilitychange", onFront);
    };
  }, [reload]);

  return (
    <main
      id="main"
      tabIndex={-1}
      className="flex min-h-screen flex-col items-center bg-bg px-6 py-16"
      data-testid="parent-hold"
    >
      <div className="flex w-full max-w-md flex-col gap-8">
        <header className="flex flex-col items-center">
          <BrandWordmark className="block h-8 w-auto" />
        </header>
        {deleting ? (
          <DeleteAccountView
            loading={false}
            loadFailed={false}
            onReload={reload}
            requestDeletion={async () => {
              setDeleting("busy");
              try {
                return await accountRepo.requestDeletion();
              } finally {
                setDeleting("review");
              }
            }}
            deleting={deleting === "busy"}
            onKeep={() => setDeleting(null)}
          />
        ) : (
          <ParentApprovalView
            account={account}
            loading={!account}
            failed={false}
            reload={reload}
            held
            onDelete={() => setDeleting("review")}
          />
        )}
      </div>
    </main>
  );
}
