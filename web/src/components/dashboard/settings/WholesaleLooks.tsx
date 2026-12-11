"use client";

// Your Looks in Wholesale Settings (the phone app's Your Looks): each look
// with its price per piece for buyers; a tap prices it, Remove Price takes it
// out of the collection.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { useState } from "react";
import { ShoppingBag } from "@/components/icons";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Sheet } from "@/components/ui/Sheet";
import { useWholesaleLooks } from "@/controllers/use-trade";
import { formatMoney, inputToMinor, minorToInput } from "@/lib/format";
import { useT } from "@/i18n/I18nProvider";
import type { WholesaleLook } from "@/models/entities/trade";
import { GroupTitle, SettingsRow } from "./SettingsRow";
import { TextLine } from "./TradeParts";

function LookForm({
  look,
  looks,
  onDone,
}: {
  look: WholesaleLook;
  looks: ReturnType<typeof useWholesaleLooks>;
  onDone: () => void;
}) {
  const t = useT();
  const [price, setPrice] = useState(
    minorToInput(look.price_minor, look.currency),
  );
  const [currency, setCurrency] = useState(look.currency);
  const [units, setUnits] = useState(String(look.min_units));
  const [invalid, setInvalid] = useState(false);
  const code = currency.trim().toUpperCase();
  return (
    <div className="flex flex-col gap-3 pb-2">
      {invalid ? (
        <Banner tone="warn">{t("wholesaleLookInvalid")}</Banner>
      ) : null}
      {looks.failure ? (
        <Banner tone="warn">{t("wholesaleLookSaveFailed")}</Banner>
      ) : null}
      <TextLine
        label={t("wholesaleLookPrice")}
        value={price}
        onChange={setPrice}
        type="text"
      />
      <TextLine
        label={t("wholesaleLookCurrency")}
        value={currency}
        onChange={setCurrency}
        maxLength={3}
      />
      <TextLine
        label={t("wholesaleLookMinUnits")}
        value={units}
        onChange={setUnits}
        type="number"
      />
      <ButtonGroup fill>
        <Button
          loading={looks.busy}
          onClick={async () => {
            const minor = inputToMinor(price, code);
            const pieces = Number(units);
            if (
              minor === null ||
              minor <= 0 ||
              !Number.isInteger(pieces) ||
              pieces < 1 ||
              !/^[A-Z]{3}$/.test(code)
            ) {
              return setInvalid(true);
            }
            setInvalid(false);
            const ok = await looks.save(look.post_id, {
              price_minor: minor,
              currency: code,
              min_units: pieces,
            });
            if (ok) onDone();
          }}
        >
          {t("pressSave")}
        </Button>
        {look.price_minor !== null ? (
          <Button
            kind="secondary"
            loading={looks.busy}
            onClick={async () => {
              if (await looks.remove(look.post_id)) onDone();
            }}
          >
            {t("wholesaleLookRemove")}
          </Button>
        ) : null}
      </ButtonGroup>
    </div>
  );
}

export function WholesaleLooks() {
  const t = useT();
  const looks = useWholesaleLooks();
  const [editing, setEditing] = useState<WholesaleLook | null>(null);
  if (looks.state.status !== "ready") return null;
  const items = looks.state.data;
  return (
    <div data-testid="wholesale-looks" className="flex flex-col pb-6">
      <GroupTitle>{t("wholesaleMyLooks")}</GroupTitle>
      {items.length === 0 ? (
        <p className="px-page text-body text-text-2">
          {t("wholesaleLooksEmpty")}
        </p>
      ) : (
        items.map((look) => (
          <SettingsRow
            key={look.post_id}
            icon={ShoppingBag}
            title={look.caption}
            subtitle={
              look.price_minor === null
                ? t("wholesaleFromUnits", { units: look.min_units })
                : `${formatMoney(look.price_minor, look.currency)} · ${t(
                    "wholesaleFromUnits",
                    { units: look.min_units },
                  )}`
            }
            wrapSubtitle
            onClick={() => setEditing(look)}
          />
        ))
      )}
      <Sheet
        open={editing !== null}
        onOpenChange={(open) => {
          if (!open) setEditing(null);
        }}
        title={editing?.caption ?? ""}
        size="compact"
      >
        {editing ? (
          <LookForm
            key={editing.post_id}
            look={editing}
            looks={looks}
            onDone={() => setEditing(null)}
          />
        ) : null}
      </Sheet>
    </div>
  );
}
