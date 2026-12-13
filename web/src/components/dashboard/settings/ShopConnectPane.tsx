"use client";

// Cueprise Store: a designer connects the https address of their store's API,
// and its ready-made items show on their profile as a Shop tab (R33).
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Field } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import { useCallback, useEffect, useState } from "react";
import { useRouter } from "next/navigation";
import { ShoppingBag } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { ApiError } from "@/lib/api";
import type { Shop } from "@/models";
import { shopRepo } from "@/models/repositories/shop-repo";
import { Button } from "@/components/ui/Button";
import { useToasts } from "../toast-context";
import { PANE_FORM } from "./PaneParts";
import { EmptyState } from "@/components/ui/EmptyState";
import { SETTINGS_HOME } from "./settings-nav";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

export function ShopConnectPane() {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const designer = account?.designer.enabled === true;
  const [mine, setMine] = useState<Shop | null>(null);
  const [apiUrl, setApiUrl] = useState("");
  const [storefront, setStorefront] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const load = useCallback(() => {
    shopRepo.mine().then(setMine, () => setError("Couldn’t read your store."));
  }, []);
  useEffect(() => {
    if (designer) load();
  }, [designer, load]);

  async function connect() {
    setBusy(true);
    setError(null);
    try {
      await shopRepo.connect(apiUrl.trim(), storefront.trim() || undefined);
      showToast({ kind: "success", message: N_("Store connected") });
      load();
    } catch (e) {
      setError(
        e instanceof ApiError ? e.message : "Something went wrong. Try again.",
      );
    } finally {
      setBusy(false);
    }
  }

  async function disconnect() {
    setBusy(true);
    try {
      await shopRepo.disconnect();
      setMine({ connected: false, items: [] });
      showToast({ message: N_("Store disconnected") });
    } catch {
      setError("Couldn’t disconnect the store. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section
      aria-label={t("Cueprise Store")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="shop-pane"
    >
      <PageHeader
        title={t("Cueprise Store")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {!designer ? (
        <EmptyState
          context="notice"
          role="status"
          icon={ShoppingBag}
          className="flex-1 justify-center"
          line={t("Connect a Cueprise store from a designer profile.")}
          ctaLabel={t("Become a Designer")}
          onCta={() => router.push("/dashboard/settings/designer")}
        />
      ) : mine?.connected ? (
        <div
          className={`flex flex-col gap-4 px-page pb-6 pt-2 md:pt-6 ${PANE_FORM}`}
        >
          <p className="text-body-lg font-semibold text-text">
            {mine.store?.name}
          </p>
          <p className="text-body text-text-2">
            {t("Your ready-made items show on your profile in the Shop tab.")}
          </p>
          <Button
            kind="secondary"
            disabled={busy}
            onClick={() => void disconnect()}
          >
            {t("Disconnect Store")}
          </Button>
        </div>
      ) : (
        <form
          className={`flex flex-col gap-4 px-page pb-6 pt-2 md:pt-6 ${PANE_FORM}`}
          onSubmit={(e) => {
            e.preventDefault();
            void connect();
          }}
        >
          <p className="text-body text-text-2">
            {t(
              "Add the https address of your store’s API. Your ready-made items then show on your profile.",
            )}
          </p>
          <Field label={t("Store API address")}>
            {({ id, describedBy }) => (
              <Input
                id={id}
                aria-describedby={describedBy}
                type="url"
                inputMode="url"
                placeholder={t("https://api.yourstore.com")}
                value={apiUrl}
                onChange={(e) => setApiUrl(e.target.value)}
              />
            )}
          </Field>
          <Field label={t("Storefront address (optional)")}>
            {({ id, describedBy }) => (
              <Input
                id={id}
                aria-describedby={describedBy}
                type="url"
                inputMode="url"
                placeholder={t("https://yourstore.com")}
                value={storefront}
                onChange={(e) => setStorefront(e.target.value)}
              />
            )}
          </Field>
          {error ? (
            <p role="alert" className="text-body text-error">
              {error}
            </p>
          ) : null}
          <Button
            kind="primary"
            type="submit"
            disabled={busy || apiUrl.trim() === ""}
          >
            {t("Connect Store")}
          </Button>
        </form>
      )}
    </section>
  );
}
