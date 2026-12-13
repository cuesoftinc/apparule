"use client";

// A designer's wholesale collection for a buyer: terms, the looks with their
// prices (locked until staff verify the buyer) and a form to start an inquiry.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { Shirt } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { RowsSkeleton } from "@/components/dashboard/settings/PaneParts";
import {
  GroupTitle,
  SettingsRow,
} from "@/components/dashboard/settings/SettingsRow";
import { TextLine } from "@/components/dashboard/settings/TradeParts";
import { useCollection } from "@/controllers/use-trade";
import { OrderBuilder } from "./OrderBuilder";
import { formatMoney } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import type { WholesaleCollection } from "@/models/entities/trade";
import { ErrorState } from "@/components/ui/ErrorState";

function InquiryForm({
  collection,
}: {
  collection: ReturnType<typeof useCollection>;
}) {
  const t = useT();
  const [subject, setSubject] = useState("");
  const [message, setMessage] = useState("");
  const [sent, setSent] = useState(false);
  return (
    <div
      className="flex flex-col gap-3 px-page pt-3"
      data-testid="inquiry-form"
    >
      {sent ? <Banner tone="info">{t("inquirySentToast")}</Banner> : null}
      {collection.failure ? (
        <Banner tone="warn">{t("inquirySendFailed")}</Banner>
      ) : null}
      <TextLine
        label={t("inquirySubject")}
        value={subject}
        onChange={setSubject}
        maxLength={120}
      />
      <TextLine
        label={t("inquiryMessage")}
        value={message}
        onChange={setMessage}
        maxLength={2000}
        multiline
      />
      <Button
        loading={collection.busy}
        onClick={async () => {
          if (!subject.trim() || !message.trim()) return;
          const started = await collection.start(
            subject.trim(),
            message.trim(),
          );
          if (started) {
            setSent(true);
            setSubject("");
            setMessage("");
          }
        }}
      >
        {t("inquirySend")}
      </Button>
    </div>
  );
}

function Looks({
  data,
  collection,
  username,
}: {
  data: WholesaleCollection;
  collection: ReturnType<typeof useCollection>;
  username: string;
}) {
  const t = useT();
  return (
    <div className="flex flex-col pb-6">
      <p className="px-page pt-2 text-body text-text-2">
        {t("wholesaleMinOrder", { units: data.terms.min_order_units })}
        {" · "}
        {t("wholesaleLead", { days: data.terms.lead_time_days })}
      </p>
      {data.terms.terms ? (
        <p className="px-page pt-1 text-body text-text-2">{data.terms.terms}</p>
      ) : null}
      {data.prices_locked ? (
        <div className="px-page pt-2">
          <Banner tone="info">{t("wholesalePricesLocked")}</Banner>
        </div>
      ) : null}
      <GroupTitle>{t("wholesaleLooks")}</GroupTitle>
      {data.looks.length === 0 ? (
        <p className="px-page text-body text-text-2">
          {t("wholesaleLooksEmpty")}
        </p>
      ) : (
        data.looks.map((look) => (
          <SettingsRow
            key={look.post_id}
            icon={Shirt}
            title={look.caption}
            subtitle={t("wholesaleFromUnits", { units: look.min_units })}
            value={
              look.price_minor === null
                ? undefined
                : formatMoney(look.price_minor, look.currency)
            }
            chevron={false}
          />
        ))
      )}
      <OrderBuilder username={username} data={data} />
      <GroupTitle>{t("wholesaleAsk")}</GroupTitle>
      <InquiryForm collection={collection} />
    </div>
  );
}

export function CollectionScreen({ username }: { username: string }) {
  const t = useT();
  const router = useRouter();
  const collection = useCollection(username);
  const state = collection.state;
  return (
    <section
      aria-label={t("wholesaleTitle")}
      className="mx-auto flex min-w-0 max-w-[640px] flex-1 flex-col"
      data-testid="collection-screen"
    >
      <PageHeader
        title={
          state.status === "ready"
            ? state.data.designer.display_name
            : t("wholesaleTitle")
        }
        back={{ onBack: () => router.back() }}
      />
      {state.status === "loading" ? (
        <RowsSkeleton sections={[3]} />
      ) : state.status === "denied" ? (
        <p className="px-page pt-2 text-body text-text-2">
          {state.reason === "not_found"
            ? t("wholesaleClosed")
            : t("wholesaleNeedsBuyer")}
        </p>
      ) : state.status === "error" ? (
        <ErrorState
          fill
          title={t("buyerLoadFailedTitle")}
          onRetry={collection.reload}
        />
      ) : (
        <Looks data={state.data} collection={collection} username={username} />
      )}
    </section>
  );
}
