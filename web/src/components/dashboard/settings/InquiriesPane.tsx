"use client";

// Wholesale inquiries: the threads the account is a party to, and one thread
// with its replies, the designer's quote and closing it.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { useState } from "react";
import { useRouter } from "next/navigation";
import clsx from "clsx";
import { MessageSquare } from "@/components/icons";
import { Button } from "@/components/ui/Button";
import { EmptyState } from "@/components/ui/EmptyState";
import { useInquiries, useInquiry } from "@/controllers/use-trade";
import { PagedFooter } from "@/components/ui/PagedFooter";
import { formatAgo, formatMoney, formatTimeLocal } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import type { Inquiry } from "@/models/entities/trade";
import { RowsSkeleton } from "./PaneParts";
import { SettingsRow } from "./SettingsRow";
import { SETTINGS_HOME } from "./settings-nav";
import { TextLine } from "./TradeParts";
import { ErrorState } from "@/components/ui/ErrorState";

function Thread({
  inquiry: head,
  onBack,
}: {
  inquiry: Inquiry;
  onBack: () => void;
}) {
  const t = useT();
  const thread = useInquiry(head.id);
  const [body, setBody] = useState("");
  const [quoting, setQuoting] = useState(false);
  const [units, setUnits] = useState("");
  const [price, setPrice] = useState("");
  const [lead, setLead] = useState("");
  const [currency, setCurrency] = useState("");
  const inquiry = thread.state.status === "ready" ? thread.state.data : head;
  const open = inquiry.state === "open";
  const send = async () => {
    const text = body.trim();
    if (!text) return;
    let quote;
    if (quoting) {
      const u = Number(units);
      const p = Number(price);
      const l = Number(lead);
      const code = currency.trim().toUpperCase();
      if (!(u > 0 && p > 0 && l > 0) || !/^[A-Z]{3}$/.test(code)) return;
      quote = {
        min_units: u,
        unit_price_minor: Math.round(p * 100),
        currency: code,
        lead_time_days: l,
      };
    }
    if (await thread.reply(text, quote)) {
      setBody("");
      setQuoting(false);
    }
  };
  return (
    <div className="flex flex-col" data-testid="inquiry-thread">
      <PageHeader
        title={inquiry.subject}
        back={{ onBack: onBack }}
        headingLevel={2}
      />
      <div className="flex flex-col gap-2 px-page py-3">
        {inquiry.as === "designer" && inquiry.buyer_status !== "verified" ? (
          <p className="text-caption text-text-2">
            {t("inquiryUnverifiedBuyer", { store: inquiry.store_name })}
          </p>
        ) : null}
        {(inquiry.messages ?? []).map((message) => {
          const mine =
            (message.sender_id === inquiry.buyer.id) ===
            (inquiry.as === "buyer");
          return (
            <div
              key={message.id}
              className={clsx(
                "flex max-w-[85%] flex-col gap-1 rounded-lg px-3 py-2",
                mine ? "self-end bg-accent-start/10" : "self-start bg-hover",
              )}
            >
              <p className="text-body text-text">{message.body}</p>
              {message.quote ? (
                <p className="text-body font-semibold text-text">
                  {t("inquiryQuoteLine", {
                    units: message.quote.min_units,
                    price: formatMoney(
                      message.quote.unit_price_minor,
                      message.quote.currency,
                    ),
                    days: message.quote.lead_time_days,
                  })}
                </p>
              ) : null}
              <span className="text-caption text-text-2">
                {formatTimeLocal(message.created_at)}
              </span>
            </div>
          );
        })}
      </div>
      {open ? (
        <div className="flex flex-col gap-2 px-page pb-6">
          {quoting ? (
            <>
              <TextLine
                label={t("inquiryQuoteUnits")}
                value={units}
                onChange={setUnits}
                type="number"
              />
              <TextLine
                label={t("inquiryQuotePrice")}
                value={price}
                onChange={setPrice}
                type="number"
              />
              <TextLine
                label={t("inquiryQuoteLead")}
                value={lead}
                onChange={setLead}
                type="number"
              />
              <TextLine
                label={t("webQuoteCurrency")}
                value={currency}
                onChange={setCurrency}
                maxLength={3}
              />
            </>
          ) : null}
          <TextLine
            label={t("inquiryReplyHint")}
            value={body}
            onChange={setBody}
            maxLength={2000}
            multiline
          />
          <div className="flex flex-wrap gap-2">
            <Button size="sm" loading={thread.busy} onClick={() => void send()}>
              {t("inquirySend")}
            </Button>
            {inquiry.as === "designer" ? (
              <Button
                size="sm"
                kind="secondary"
                onClick={() => setQuoting((v) => !v)}
              >
                {quoting ? t("inquiryQuoteOff") : t("inquiryQuote")}
              </Button>
            ) : null}
            <Button
              size="sm"
              kind="secondary"
              onClick={() => void thread.close()}
            >
              {t("inquiryClose")}
            </Button>
          </div>
        </div>
      ) : (
        <p className="px-page pb-6 text-caption text-text-2">
          {t("inquiryClosed")}
        </p>
      )}
    </div>
  );
}

export function InquiriesPane() {
  const t = useT();
  const router = useRouter();
  const inquiries = useInquiries();
  const [selected, setSelected] = useState<Inquiry | null>(null);
  return (
    <section
      aria-label={t("inquiriesTitle")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="inquiries-pane"
    >
      {selected ? (
        <Thread
          inquiry={selected}
          onBack={() => {
            setSelected(null);
            inquiries.reload();
          }}
        />
      ) : (
        <>
          <PageHeader
            title={t("inquiriesTitle")}
            back={{
              onBack: () => router.push(SETTINGS_HOME),
              hideFrom: "split",
            }}
            headingLevel={2}
          />
          {inquiries.state.status === "loading" ? (
            <RowsSkeleton sections={[3]} />
          ) : inquiries.state.status !== "ready" ? (
            <ErrorState
              fill
              title={t("inquiriesLoadFailedTitle")}
              onRetry={inquiries.reload}
            />
          ) : inquiries.state.data.length === 0 ? (
            <div className="flex flex-1 items-center justify-center max-md:pb-28">
              <EmptyState
                context="profile"
                icon={MessageSquare}
                line={t("inquiriesEmpty")}
              />
            </div>
          ) : (
            <>
              {inquiries.state.data.map((inquiry) => (
                <SettingsRow
                  key={inquiry.id}
                  icon={MessageSquare}
                  title={inquiry.subject}
                  subtitle={inquiry.last_message}
                  value={
                    inquiry.state === "open"
                      ? formatAgo(inquiry.last_message_at)
                      : t("inquiryClosed")
                  }
                  onClick={() => setSelected(inquiry)}
                />
              ))}
              <PagedFooter
                hasMore={inquiries.more.hasMore}
                loading={inquiries.more.loadingMore}
                failed={inquiries.more.loadMoreFailed}
                onLoadMore={inquiries.more.loadMore}
                count={inquiries.state.data.length}
                skeleton={<RowsSkeleton sections={[2]} head={false} />}
                testId="inquiries-footer"
              />
            </>
          )}
        </>
      )}
    </section>
  );
}
