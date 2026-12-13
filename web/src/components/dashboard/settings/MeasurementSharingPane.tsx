"use client";

// Measurement Sharing (R5): the designers that asked to see the caller's
// measurements, the ones that can, and a way to share with a designer first.
// Each share is the caller's consent and ends the moment they stop it.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Ruler } from "@/components/icons";
import { useMyShares } from "@/controllers/use-client-book";
import type { MeasurementShare } from "@/models/entities/client-book";
import { ApiError } from "@/lib/api";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { shareLine } from "@/components/dashboard/studio/clients/client-book-data";
import { useToasts } from "../toast-context";
import { RowsSkeleton } from "./PaneParts";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

function nameOf(share: MeasurementShare): string {
  return share.display_name.trim() || `@${share.username}`;
}

export function MeasurementSharingPane() {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const data = useMyShares();
  const [designer, setDesigner] = useState("");
  const [busy, setBusy] = useState<string | null>(null);
  const [formError, setFormError] = useState<string | null>(null);

  const run = async (key: string, work: () => Promise<unknown>, ok: string) => {
    setBusy(key);
    try {
      await work();
      showToast({ kind: "success", message: ok });
    } catch {
      showToast({
        kind: "error",
        message: N_("Couldn’t save that — try again"),
      });
    } finally {
      setBusy(null);
    }
  };

  const shareFirst = async () => {
    const name = designer.trim().replace(/^@/, "");
    if (!name) return;
    setBusy("new");
    setFormError(null);
    try {
      await data.shareWith(name);
      setDesigner("");
      showToast({ kind: "success", message: N_("Shared with the designer") });
    } catch (e) {
      setFormError(
        e instanceof ApiError && e.code === "minor_cannot_share"
          ? "Answer the age question before sharing measurements with a designer."
          : e instanceof ApiError && e.status === 422
            ? "No designer has that username."
            : "Couldn’t share — try again.",
      );
    } finally {
      setBusy(null);
    }
  };

  const requests = data.shares.filter(
    (s) => s.status === "pending" && s.requested_by === "designer",
  );
  const active = data.shares.filter((s) => s.status === "active");
  const ended = data.shares.filter(
    (s) => s.status === "revoked" || s.status === "declined",
  );

  return (
    <section
      aria-label={t("Measurement Sharing")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="measurement-sharing-pane"
    >
      <PageHeader
        title={t("Measurement Sharing")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {data.loading ? (
        <RowsSkeleton sections={[1, 2]} />
      ) : data.error ? (
        <ErrorState
          fill
          title={t("Couldn’t load your sharing")}
          onRetry={() => data.reload()}
        />
      ) : (
        <div className="flex flex-col">
          <p className="px-page pt-2 text-body text-text-2">
            {t(
              "A designer you share with sees your newest saved measurements and keeps up with them when you measure again. They never see your photos. Stop sharing and they lose them at once.",
            )}
          </p>
          {requests.length > 0 ? (
            <GroupTitle>{t("Requests")}</GroupTitle>
          ) : null}
          {requests.map((share) => (
            <SettingsRow
              key={share.id}
              icon={Ruler}
              title={nameOf(share)}
              subtitle={shareLine(share)}
              testId="share-request"
              trailing={
                <span className="flex gap-2">
                  <Button
                    kind="secondary"
                    size="sm"
                    disabled={busy === share.id}
                    onClick={() =>
                      void run(
                        share.id,
                        () => data.revoke(share.id),
                        "Declined",
                      )
                    }
                  >
                    {t("Decline")}
                  </Button>
                  <Button
                    kind="primary"
                    size="sm"
                    loading={busy === share.id}
                    onClick={() =>
                      void run(share.id, () => data.accept(share.id), "Shared")
                    }
                  >
                    {t("Share")}
                  </Button>
                </span>
              }
            />
          ))}
          <GroupTitle>{t("Sharing With")}</GroupTitle>
          {active.length === 0 ? (
            <p className="px-page pb-2 text-body text-text-2">
              {t("No designer can see your measurements.")}
            </p>
          ) : (
            active.map((share) => (
              <SettingsRow
                key={share.id}
                icon={Ruler}
                title={nameOf(share)}
                subtitle={shareLine(share)}
                testId="share-active"
                trailing={
                  <Button
                    kind="quietDanger"
                    size="sm"
                    loading={busy === share.id}
                    onClick={() =>
                      void run(
                        share.id,
                        () => data.revoke(share.id),
                        "Stopped sharing",
                      )
                    }
                  >
                    {t("Stop Sharing")}
                  </Button>
                }
              />
            ))
          )}
          <GroupTitle>{t("Share With a Designer")}</GroupTitle>
          <form
            className="flex flex-col gap-2 px-page pb-4"
            onSubmit={(e) => {
              e.preventDefault();
              void shareFirst();
            }}
          >
            <div className="flex items-start gap-3">
              <Input
                aria-label={t("Designer username")}
                placeholder={t("@designer")}
                value={designer}
                autoComplete="off"
                autoCapitalize="none"
                error={formError ?? undefined}
                onChange={(e) => setDesigner(e.target.value)}
                className="min-w-0 flex-1"
              />
              <Button
                type="submit"
                kind="primary"
                loading={busy === "new"}
                disabled={designer.trim() === ""}
              >
                {t("Share")}
              </Button>
            </div>
          </form>
          {ended.length > 0 ? <GroupTitle>{t("Stopped")}</GroupTitle> : null}
          {ended.map((share) => (
            <SettingsRow
              key={share.id}
              icon={Ruler}
              title={nameOf(share)}
              subtitle={shareLine(share)}
            />
          ))}
        </div>
      )}
    </section>
  );
}
