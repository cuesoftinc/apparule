"use client";

// Apparule Cloud (APP-002): ask for a hosted instance, and follow each request
// from queued to active. Staff provision by hand and the person is told when
// the status changes. Loading, empty, error and consent-required states.
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Lock } from "@/components/icons";
import { useCloudRequests } from "@/controllers/use-cloud-requests";
import { INSTANCE_NOTES_MAX, type InstanceRequest } from "@/models";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Bone } from "@/components/ui/Skeleton";
import { formatAgoPhrase } from "@/lib/format";
import { SETTINGS_HOME } from "@/components/dashboard/settings/settings-nav";
import {
  AppPage,
  PageBody,
  PageHeader,
  PageState,
} from "@/components/dashboard/page-scaffold";
import { StatePanel } from "@/components/dashboard/safety/StatePanel";
import { useToasts } from "@/components/dashboard/toast-context";
import { InstanceStatusPill } from "./InstanceStatusPill";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const PRIVACY_HREF = "/dashboard/settings/privacy";

function RequestRow({ request }: { request: InstanceRequest }) {
  const t = useT();
  return (
    <li
      data-testid="cloud-request"
      className="flex flex-col gap-1.5 border-b border-border py-4 last:border-b-0"
    >
      <div className="flex items-center justify-between gap-3">
        <span className="text-caption text-text-2">
          {t("Requested {ago}", { ago: formatAgoPhrase(request.created_at) })}
        </span>
        <InstanceStatusPill status={request.status} />
      </div>
      {request.notes ? (
        <p className="whitespace-pre-line break-words text-body text-text">
          {request.notes}
        </p>
      ) : null}
      {request.staff_note ? (
        <p className="break-words text-body text-text-2">
          {t("From the team: {note}", { note: request.staff_note })}
        </p>
      ) : null}
      {request.instance_url ? (
        <a
          href={request.instance_url}
          target="_blank"
          rel="noreferrer"
          className="w-fit max-w-full cursor-pointer break-all text-body font-semibold text-accent-text hover:underline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent-start"
        >
          {request.instance_url}
        </a>
      ) : null}
    </li>
  );
}

function RequestsSkeleton() {
  const t = useT();
  return (
    <div role="status" aria-busy="true" aria-label={t("Loading")}>
      {[0, 1, 2].map((i) => (
        <div
          key={i}
          className="flex flex-col gap-2 border-b border-border py-4"
        >
          <div className="flex items-center justify-between gap-3">
            <Bone className="h-3 w-28 rounded-pill" />
            <Bone className="h-6 w-20 rounded-pill" />
          </div>
          <Bone className="h-4 w-full max-w-md rounded-pill" />
          <Bone className="h-4 w-48 rounded-pill" />
        </div>
      ))}
    </div>
  );
}

export function CloudRequestView() {
  const t = useT();
  const router = useRouter();
  const { showToast } = useToasts();
  const cloud = useCloudRequests();
  const [notes, setNotes] = useState("");

  const submit = async () => {
    if (cloud.sending) return;
    const outcome = await cloud.request(notes.trim());
    if (outcome === "sent") {
      setNotes("");
      showToast({
        kind: "success",
        message: t("Request sent. We will tell you when it changes."),
      });
    } else if (outcome === "failed") {
      showToast({
        kind: "error",
        message: t("Couldn’t send the request — try again."),
      });
    }
  };

  const header = (
    <PageHeader
      title={t("Apparule Cloud")}
      back={{
        label: N_("Back"),
        onBack: () => router.push(SETTINGS_HOME),
      }}
    />
  );

  if (cloud.error && !cloud.loading) {
    return (
      <AppPage>
        {header}
        <PageState>
          <StatePanel
            kind="error"
            title={t("Couldn’t load your requests")}
            body={t("Check your connection and try again.")}
            actionLabel={t("Try Again")}
            onAction={() => void cloud.reload()}
          />
        </PageState>
      </AppPage>
    );
  }

  return (
    <AppPage>
      {header}
      <PageBody>
        <div className="flex max-w-2xl flex-col gap-6 px-page md:px-0">
          <p className="text-body text-text-2">
            {t(
              "Ask for a hosted Apparule instance. We set it up by hand and tell you when it is ready.",
            )}
          </p>
          {cloud.consentRequired ? (
            <StatePanel
              kind="denied"
              icon={Lock}
              title={t("Accept the terms first")}
              body={t(
                "Accept the terms and privacy notice to ask for an instance.",
              )}
              actionLabel={t("Privacy and Consent")}
              onAction={() => router.push(PRIVACY_HREF)}
            />
          ) : (
            <form
              className="flex flex-col gap-3"
              onSubmit={(e) => {
                e.preventDefault();
                void submit();
              }}
            >
              <Input
                kind="textarea"
                aria-label={t("Notes")}
                placeholder={t("Tell us about your team and what you need")}
                maxLength={INSTANCE_NOTES_MAX}
                value={notes}
                onChange={(e) => setNotes(e.target.value)}
              />
              <Button
                kind="primary"
                type="submit"
                loading={cloud.sending}
                className="self-start"
              >
                {t("Request an Instance")}
              </Button>
            </form>
          )}
          <section aria-label={t("Your Requests")} className="flex flex-col">
            <h2 className="pb-1 font-display text-body-lg font-semibold text-text">
              {t("Your Requests")}
            </h2>
            {cloud.loading ? (
              <RequestsSkeleton />
            ) : cloud.requests.length === 0 ? (
              <p
                role="status"
                data-state="empty"
                className="py-4 text-body text-text-2"
              >
                {t(
                  "No requests yet. Your requests and their status show up here.",
                )}
              </p>
            ) : (
              <ul aria-label={t("Your Requests")}>
                {cloud.requests.map((request) => (
                  <RequestRow key={request.id} request={request} />
                ))}
              </ul>
            )}
          </section>
        </div>
      </PageBody>
    </AppPage>
  );
}
