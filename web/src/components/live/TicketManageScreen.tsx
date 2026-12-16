"use client";

// Event tickets for the host (R23): the tier editor (name, price, quantity)
// and the sales summary. Each row is a designed
// part, with the currency chosen in a dialog, never a native select.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Pressable } from "@/components/ui/Pressable";
import { Lock, Ticket } from "@/components/icons";
import { useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AdsCurrencyDialog } from "@/components/ads/AdsCurrencyDialog";
import { DialogField, TextField } from "@/components/ui/FormFields";
import {
  CURRENCY_NAMES,
  currencyFieldLabel,
} from "@/components/ads/ads-format";
import { AppPage } from "@/components/dashboard/page-scaffold";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { hostingAccess, useEvent } from "@/controllers/use-events";
import {
  checkTierForm,
  parsePriceMinor,
  priceInput,
  useSales,
  useTierEditor,
  type TierFieldErrors,
} from "@/controllers/use-tickets";
import { useAuth } from "@/auth/AuthContext";
import { useViewerCurrency } from "@/controllers/use-viewer-currency";
import { formatMoney } from "@/lib/format";
import type { TicketTier } from "@/models/entities/ticketing";
import { LIVE_PHONE_COLUMN, LiveState } from "./live-page";
import { PillButton } from "./organiser-parts";
import { useT } from "@/i18n/I18nProvider";
import { N_, tNow } from "@/i18n/marker";

const CURRENCIES = Object.keys(CURRENCY_NAMES);

const priceText = (tier: TicketTier) =>
  tier.price_minor === 0
    ? tNow("Free")
    : formatMoney(tier.price_minor, tier.currency);

interface Draft {
  id: string | null;
  name: string;
  price: string;
  quantity: string;
  currency: string;
  locked: boolean;
}

const newDraft = (currency: string): Draft => ({
  id: null,
  name: "",
  price: "",
  quantity: "",
  currency,
  locked: false,
});

function TierDialog({
  draft,
  onClose,
  onSave,
  failure,
}: {
  draft: Draft | null;
  onClose: () => void;
  onSave: (draft: Draft) => Promise<boolean>;
  failure: string | null;
}) {
  const t = useT();
  return (
    <Sheet
      open={draft !== null}
      onOpenChange={(open) => !open && onClose()}
      title={draft?.id ? t("Edit Tier") : t("Add Tier")}
      centered
    >
      {draft ? (
        <TierForm
          key={draft.id ?? "new"}
          initial={draft}
          onSave={onSave}
          failure={failure}
        />
      ) : null}
    </Sheet>
  );
}

function TierForm({
  initial,
  onSave,
  failure,
}: {
  initial: Draft;
  onSave: (draft: Draft) => Promise<boolean>;
  failure: string | null;
}) {
  const t = useT();
  const [draft, setDraft] = useState(initial);
  const [errors, setErrors] = useState<TierFieldErrors>({});
  const [picking, setPicking] = useState(false);
  const [busy, setBusy] = useState(false);

  const submit = async () => {
    // No currency is assumed: with none known yet, the choice opens first.
    if (!draft.currency) {
      setPicking(true);
      return;
    }
    const priceMinor = parsePriceMinor(draft.price, draft.currency);
    const quantity = /^\d+$/.test(draft.quantity.trim())
      ? Number(draft.quantity)
      : null;
    const found = checkTierForm({ name: draft.name, priceMinor, quantity });
    setErrors(found);
    if (Object.keys(found).length > 0) return;
    setBusy(true);
    await onSave(draft);
    setBusy(false);
  };

  return (
    <form
      noValidate
      className="flex flex-col gap-2"
      onSubmit={(e) => {
        e.preventDefault();
        void submit();
      }}
    >
      <TextField
        label={t("Tier Name")}
        value={draft.name}
        maxLength={60}
        error={errors.name}
        onChange={(e) => setDraft({ ...draft, name: e.target.value })}
      />
      <DialogField
        label={t("Currency")}
        value={currencyFieldLabel(draft.currency)}
        onOpen={() => (draft.locked ? undefined : setPicking(true))}
        helper={
          draft.locked ? t("The price is fixed once a ticket sold.") : undefined
        }
      />
      <TextField
        label={t("Price")}
        inputMode="decimal"
        value={draft.price}
        disabled={draft.locked}
        placeholder={t("0 for free")}
        error={errors.price}
        onChange={(e) => setDraft({ ...draft, price: e.target.value })}
      />
      <TextField
        label={t("Quantity")}
        inputMode="numeric"
        value={draft.quantity}
        error={errors.quantity}
        onChange={(e) => setDraft({ ...draft, quantity: e.target.value })}
      />
      {failure ? (
        <p role="alert" className="text-caption text-error">
          {failure}
        </p>
      ) : null}
      <Button type="submit" className="mt-3 w-full" loading={busy}>
        {draft.id ? t("Save Tier") : t("Add Tier")}
      </Button>
      <AdsCurrencyDialog
        open={picking}
        onOpenChange={setPicking}
        currencies={CURRENCIES}
        value={draft.currency}
        onSelect={(currency) => {
          setDraft({ ...draft, currency });
          setPicking(false);
        }}
      />
    </form>
  );
}

function TiersSkeleton() {
  return (
    <ul aria-hidden data-testid="tiers-skeleton" className="mt-3">
      {[0, 1, 2].map((i) => (
        <li
          key={i}
          className="flex h-[68px] items-center gap-3 border-b border-border"
        >
          <span className="flex min-w-0 flex-1 flex-col gap-2">
            <SkeletonBlock className="h-3 w-28 rounded-pill" />
            <SkeletonBlock className="h-2.5 w-40 rounded-pill" />
          </span>
          <SkeletonBlock className="h-8 w-14 rounded-pill" />
          <SkeletonBlock className="h-8 w-[68px] rounded-pill" />
        </li>
      ))}
    </ul>
  );
}

function SalesSkeleton() {
  return (
    <div
      aria-hidden
      data-testid="sales-skeleton"
      className="grid grid-cols-2 gap-3"
    >
      {[0, 1].map((i) => (
        <div
          key={i}
          className="flex h-[84px] flex-col justify-center gap-2 rounded-card border border-border px-page"
        >
          <SkeletonBlock className="h-2.5 w-16 rounded-pill" />
          <SkeletonBlock className="h-5 w-24 rounded-pill" />
        </div>
      ))}
    </div>
  );
}

export function TicketManageScreen({ eventId }: { eventId: string }) {
  const t = useT();
  const { account } = useAuth();
  const access = hostingAccess(account);
  const event = useEvent(eventId);
  const editor = useTierEditor(eventId);
  const sales = useSales(eventId);
  const [draft, setDraft] = useState<Draft | null>(null);
  const viewerCurrency = useViewerCurrency();
  const back = {
    label: N_("Back to event"),
    href: `/dashboard/events/${eventId}`,
  };

  const hostEvent = event.state.status === "ready" ? event.state.data : null;
  const denied =
    access !== "allowed" ||
    event.state.status === "denied" ||
    (hostEvent !== null && !hostEvent.is_host);
  if (denied) {
    return (
      <AppPage className={LIVE_PHONE_COLUMN}>
        <div
          data-testid="ticket-manage"
          data-state="denied"
          className="flex flex-1 flex-col"
        >
          <PageHeader title={t("Tickets")} back={back} />
          <LiveState>
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="denied"
              icon={Lock}
              title={t("Only the host manages tickets")}
              body={t("Open an event you host to set up its tickets.")}
              actionLabel={t("My Events")}
              actionHref="/dashboard/events/mine"
            />
          </LiveState>
        </div>
      </AppPage>
    );
  }

  const tiers = editor.state.status === "ready" ? editor.state.data : [];
  // A new tier takes the currency the event already sells in, else the viewer's.
  const NEW_DRAFT = newDraft(tiers[0]?.currency ?? viewerCurrency ?? "");
  const loading = editor.state.status === "loading";
  const save = async (d: Draft) => {
    const priceMinor = parsePriceMinor(d.price, d.currency) ?? 0;
    const quantity = Number(d.quantity);
    const ok = d.id
      ? await editor.edit(d.id, {
          name: d.name.trim(),
          price_minor: priceMinor,
          currency: d.currency,
          quantity,
        })
      : await editor.add({
          name: d.name.trim(),
          price_minor: priceMinor,
          currency: d.currency,
          quantity,
        });
    if (ok) {
      setDraft(null);
      sales.reload();
    }
    return ok;
  };

  const s = sales.state.status === "ready" ? sales.state.data : null;
  return (
    <AppPage className={LIVE_PHONE_COLUMN}>
      <div
        data-testid="ticket-manage"
        data-state={editor.state.status}
        className="flex flex-1 flex-col"
      >
        <PageHeader
          title={t("Tickets")}
          back={back}
          action={
            <PillButton
              tone="accent"
              onClick={() => {
                editor.clearFailure();
                setDraft(NEW_DRAFT);
              }}
            >
              {t("Add Tier")}
            </PillButton>
          }
        />
        <div className="px-page pb-10 pt-3 md:px-0 md:pt-6">
          <h2 className="mb-3 text-body font-semibold text-text">
            {t("Sales")}
          </h2>
          {sales.state.status === "loading" ? <SalesSkeleton /> : null}
          {s ? (
            <div data-testid="sales-summary" className="grid grid-cols-2 gap-3">
              <div className="flex h-[84px] flex-col justify-center rounded-card border border-border px-page">
                <span className="text-caption text-text-2">
                  {t("Tickets Sold")}
                </span>
                <span className="tnum font-display text-title-lg font-semibold text-text">
                  {s.sold}
                </span>
              </div>
              <div className="flex h-[84px] flex-col justify-center rounded-card border border-border px-page">
                <span className="text-caption text-text-2">{t("Gross")}</span>
                <span className="tnum font-display text-title-lg font-semibold text-text">
                  {formatMoney(
                    s.gross_minor,
                    s.currency || viewerCurrency || "",
                  )}
                </span>
              </div>
            </div>
          ) : null}
          {sales.state.status === "error" ? (
            <p role="alert" className="text-body text-text-2">
              {t("Couldn’t load sales.")}{" "}
              <Pressable
                type="button"
                onClick={sales.reload}
                className="cursor-pointer font-semibold text-accent-text hover:underline"
              >
                {t("Try Again")}
              </Pressable>
            </p>
          ) : null}
          <h2 className="mt-8 text-body font-semibold text-text">
            {t("Tiers")}
          </h2>
          {loading ? <TiersSkeleton /> : null}
          {editor.state.status === "error" ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind={editor.state.offline ? "offline" : "error"}
              title={t("Couldn't load tiers")}
              body={t("Check your connection and try again.")}
              actionLabel={t("Try Again")}
              onAction={editor.reload}
            />
          ) : null}
          {editor.state.status === "ready" && tiers.length === 0 ? (
            <AdsStateMessage
              bodyClassName="max-w-[280px]"
              kind="empty"
              icon={Ticket}
              title={t("No tickets on sale")}
              body={t("Add a tier to start selling. A free tier works too.")}
              actionLabel={t("Add Tier")}
              onAction={() => setDraft(NEW_DRAFT)}
            />
          ) : null}
          {tiers.length > 0 ? (
            <ul aria-label={t("Ticket tiers")} className="mt-3">
              {tiers.map((tier) => (
                <li
                  key={tier.id}
                  data-testid="tier-row"
                  className="flex h-[68px] items-center gap-3 border-b border-border"
                >
                  <span className="flex min-w-0 flex-1 flex-col">
                    <span className="truncate text-body font-semibold text-text">
                      {tier.name}
                    </span>
                    <span className="tnum truncate text-caption text-text-2">
                      {priceText(tier)} · {tier.sold} {t("of")} {tier.quantity}{" "}
                      {t("sold")}
                    </span>
                  </span>
                  <PillButton
                    aria-label={t("Edit {name}", { name: tier.name })}
                    onClick={() => {
                      editor.clearFailure();
                      setDraft({
                        id: tier.id,
                        name: tier.name,
                        price: priceInput(tier.price_minor, tier.currency),
                        quantity: String(tier.quantity),
                        currency: tier.currency,
                        locked: tier.sold > 0,
                      });
                    }}
                  >
                    {t("Edit")}
                  </PillButton>
                  <PillButton
                    aria-label={t("Remove {name}", { name: tier.name })}
                    disabled={tier.sold > 0}
                    onClick={() => void editor.remove(tier.id)}
                  >
                    {t("Remove")}
                  </PillButton>
                </li>
              ))}
            </ul>
          ) : null}
          {editor.failure && draft === null ? (
            <p role="alert" className="mt-3 text-caption text-error">
              {editor.failure}
            </p>
          ) : null}
        </div>
      </div>
      <TierDialog
        draft={draft}
        onClose={() => setDraft(null)}
        onSave={save}
        failure={editor.failure}
      />
    </AppPage>
  );
}
