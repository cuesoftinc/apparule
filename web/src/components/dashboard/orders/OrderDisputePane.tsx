"use client";

// Open a dispute (Figma Web 06 · Order Detail · Dispute): reason and details
// as underline fields, the submit pinned to the foot of the pane. A failed
// submit keeps the form and shows the error row on top (the Dispute Error
// frame). The payout stays frozen until support resolves it.
import { useState } from "react";
import { useRouter } from "next/navigation";
import type { DisputeReason } from "@/models";
import { useOrder } from "@/controllers/use-orders";
import { Button } from "@/components/ui/Button";
import { NoticeRow } from "@/components/ui/NoticeRow";
import { Select } from "@/components/ui/Select";
import {
  LineField,
  lineInputClass,
} from "@/components/dashboard/settings/PaneParts";
import { DISPUTE_REASONS } from "./OrderDialogs";
import {
  OrderPane,
  OrderPaneError,
  OrderPaneLoading,
  OrderPaneNoAccess,
} from "./OrderPane";
import { useT } from "@/i18n/I18nProvider";

export function OrderDisputePane({ orderId }: { orderId: string }) {
  const t = useT();
  const router = useRouter();
  const detail = useOrder(orderId);
  const order = detail.order;
  const [reason, setReason] = useState<DisputeReason | undefined>();
  const [text, setText] = useState("");
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);

  const toOrder = () => router.push(`/dashboard/orders/${orderId}`);
  if (detail.loading) {
    return (
      <OrderPaneLoading
        onBack={toOrder}
        drillIn
        backLabel={t("Back to order")}
      />
    );
  }
  if (detail.noAccess) {
    return (
      <OrderPaneNoAccess
        title={t("Order")}
        onBack={() => router.push("/dashboard/orders")}
      />
    );
  }
  if (detail.error || !order) {
    return (
      <OrderPaneError
        onBack={toOrder}
        onRetry={() => void detail.reload()}
        drillIn
        backLabel={t("Back to order")}
      />
    );
  }

  const submit = async () => {
    if (!reason || busy) return;
    setBusy(true);
    setFailed(false);
    try {
      await detail.dispute(reason, text.trim() || undefined);
      toOrder();
    } catch {
      setFailed(true);
    } finally {
      setBusy(false);
    }
  };

  return (
    <OrderPane
      title={t("Open a Dispute")}
      onBack={toOrder}
      backLabel={t("Back to order")}
      drillIn
      testId="order-dispute"
      footer={
        <Button
          kind="gradient-primary"
          className="h-[52px] w-full px-5"
          disabled={!reason}
          loading={busy}
          onClick={() => void submit()}
          data-testid="submit-dispute"
        >
          {t("Submit Dispute")}
        </Button>
      }
    >
      <form
        className="flex flex-col gap-3 px-4 md:px-0 md:pt-2"
        onSubmit={(e) => {
          e.preventDefault();
          void submit();
        }}
      >
        {failed ? (
          <NoticeRow
            icon="alert"
            tone="error"
            role="alert"
            title={t("Couldn't submit your dispute")}
            line={t("Check your connection and try again.")}
            className="-mx-4 py-0 md:mx-0"
            flush
          />
        ) : null}
        <LineField label={t("Reason")}>
          {() => (
            <Select
              variant="line"
              aria-label={t("Dispute reason")}
              placeholder={t("What went wrong?")}
              options={DISPUTE_REASONS}
              value={reason}
              onValueChange={(v) => setReason(v as DisputeReason)}
            />
          )}
        </LineField>
        <LineField
          label={t("Details")}
          helper={t("The designer and Apparule support will both see this.")}
        >
          {({ id, describedBy }) => (
            <input
              id={id}
              aria-describedby={describedBy}
              maxLength={500}
              placeholder={t("Tell us what happened")}
              value={text}
              onChange={(e) => setText(e.target.value)}
              className={lineInputClass()}
            />
          )}
        </LineField>
      </form>
    </OrderPane>
  );
}
