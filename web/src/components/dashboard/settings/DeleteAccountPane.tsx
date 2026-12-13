"use client";

// Delete Account (B7): what gets deleted, then a typed DELETE confirmation.
// The account is removed after 30 days; signing in before then cancels it.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { Field } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import clsx from "clsx";
import { useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { Heart, Image as ImageIcon, Send, User } from "@/components/icons";
import { useAuth } from "@/auth/AuthContext";
import { ApiError } from "@/lib/api";
import { DELETED, KEPT_ANCHOR, KEPT_NOTE } from "@/lib/account-deletion";
import { DELETE_ACCOUNT_PATH } from "@/lib/support";
import { useSettingsData } from "./settings-context";
import { Button } from "@/components/ui/Button";
import { PANE_FORM } from "./PaneParts";
import { Bone } from "@/components/ui/Skeleton";
import { useT } from "@/i18n/I18nProvider";
import { ErrorState } from "@/components/ui/ErrorState";

const ACCOUNT_HREF = "/dashboard/settings/account";

// What the sweep deletes, in the words the public page and the app use (lib/account-deletion.ts).
const GONE = [
  { icon: User, ...DELETED.profile },
  { icon: ImageIcon, ...DELETED.photos },
  { icon: Heart, ...DELETED.activity },
  { icon: Send, ...DELETED.messages },
].map(({ icon, title, short }) => ({ icon, title, detail: short }));

export function DeleteAccountPane() {
  const settings = useSettingsData();
  const router = useRouter();
  return (
    <DeleteAccountView
      loading={settings.loading}
      loadFailed={
        !settings.loading && Boolean(settings.error || !settings.account)
      }
      onReload={() => void settings.reload()}
      requestDeletion={settings.requestDeletion}
      deleting={settings.deleting}
      onKeep={() => router.push(ACCOUNT_HREF)}
    />
  );
}

/**
 * The Delete Account steps on their own, for Settings and for the Parent
 * Approval screen of a held account (which has no Settings).
 */
export function DeleteAccountView({
  loading,
  loadFailed,
  onReload,
  requestDeletion,
  deleting,
  onKeep,
}: {
  loading: boolean;
  loadFailed: boolean;
  onReload: () => void;
  requestDeletion: () => Promise<unknown>;
  deleting: boolean;
  onKeep: () => void;
}) {
  const t = useT();
  const auth = useAuth();
  const router = useRouter();
  const [step, setStep] = useState<"review" | "confirm">("review");
  const [typed, setTyped] = useState("");
  const [failure, setFailure] = useState<"orders" | "other" | null>(null);
  const openOrders = failure === "orders";
  const failed = failure === "other";
  const armed = typed.trim() === "DELETE";

  const remove = async () => {
    setFailure(null);
    try {
      await requestDeletion();
    } catch (e) {
      setFailure(
        e instanceof ApiError && e.code === "account_has_active_orders"
          ? "orders"
          : "other",
      );
      return;
    }
    // The API ended every session with the request: the app leaves whatever
    // the sign-out call answers.
    try {
      await auth.signOut();
    } catch {
      // the local session is cleared first; the page still leaves
    }
    router.replace("/signin");
  };

  return (
    <section
      aria-label={t("Delete Account")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="delete-pane"
    >
      <PageHeader
        title={t("Delete Account")}
        back={{
          onBack: () => (step === "confirm" ? setStep("review") : onKeep()),
        }}
        headingLevel={2}
      />
      {loadFailed ? (
        <>
          <ErrorState
            fill
            title={t("Couldn't load your account")}
            onRetry={onReload}
          />
          <div className="px-page pb-8">
            <Button kind="secondary" className="w-full" onClick={onKeep}>
              {t("Keep My Account")}
            </Button>
          </div>
        </>
      ) : step === "review" ? (
        <div
          className={clsx(
            "flex flex-1 flex-col gap-2 px-page pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
        >
          <p className="text-body-lg text-text-2">
            {t(
              "Your account is deleted after 30 days, and signing in before then cancels it.",
            )}
          </p>
          <h2 className="pt-1 text-caption font-semibold text-text-2">
            {t("What Gets Deleted")}
          </h2>
          {loading ? (
            <ul
              role="status"
              aria-busy="true"
              aria-label={t("Loading")}
              className="flex flex-col gap-4 py-2"
            >
              {GONE.map((row) => (
                <li key={row.title} className="flex items-center gap-3">
                  <Bone className="size-5 shrink-0 rounded-pill" />
                  <Bone className="h-3 w-[190px] rounded-pill" />
                </li>
              ))}
            </ul>
          ) : (
            <ul className="flex flex-col gap-2">
              {GONE.map(({ icon: Icon, title, detail }) => (
                <li key={title} className="flex items-center gap-3">
                  <span className="grid size-9 shrink-0 place-items-center rounded-pill bg-accent-start/12 text-accent-start">
                    <Icon size={18} aria-hidden />
                  </span>
                  <span className="flex flex-col">
                    <span className="text-body-lg font-medium text-text">
                      {title}
                    </span>
                    <span className="text-caption text-text-2">{detail}</span>
                  </span>
                </li>
              ))}
            </ul>
          )}
          <h2 className="pt-1 text-caption font-semibold text-text-2">
            {t("What Is Kept")}
          </h2>
          <p className="text-caption text-text-2">{KEPT_NOTE}</p>
          <Link
            href={`${DELETE_ACCOUNT_PATH}#${KEPT_ANCHOR}`}
            className="cursor-pointer self-start text-caption font-semibold text-link hover:underline"
          >
            {t("Read the Account Deletion Page")}
          </Link>
          {/* Under 744 the actions rest at the pane foot; from 744 they sit
              12 px under the content, as every Settings form's action does. */}
          <div className="mt-auto flex flex-col gap-3 pt-10 md:mt-1 md:pt-0">
            <ButtonGroup fill>
              <Button
                kind="destructive"
                disabled={loading}
                onClick={() => setStep("confirm")}
                data-testid="delete-my-account"
              >
                {t("Delete My Account")}
              </Button>
              <Button kind="secondary" onClick={onKeep}>
                {t("Keep My Account")}
              </Button>
            </ButtonGroup>
          </div>
        </div>
      ) : (
        <form
          className={clsx(
            "flex flex-1 flex-col gap-3 px-page pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (armed && !deleting) void remove();
          }}
        >
          <p className="text-body-lg text-text-2">
            {t(
              "Are you sure? Type DELETE below to confirm. You will be signed out everywhere.",
            )}
          </p>
          <Field
            label={t("Confirmation")}
            helper={
              failed ? undefined : t("You have 30 days to change your mind.")
            }
            error={
              failed ? t("Couldn't delete your account. Try again.") : undefined
            }
          >
            {({ id, describedBy }) => (
              <Input
                invalid={failed || openOrders}
                id={id}
                aria-describedby={describedBy}
                value={typed}
                autoComplete="off"
                autoCapitalize="characters"
                disabled={deleting}
                onChange={(e) => {
                  setTyped(e.target.value);
                  setFailure(null);
                }}
                data-testid="delete-confirm-input"
              />
            )}
          </Field>
          {openOrders ? (
            <p role="alert" className="text-caption text-error">
              {t(
                "Finish or cancel your open orders before deleting your account.",
              )}{" "}
              <Link
                href="/dashboard/orders"
                className="cursor-pointer font-semibold text-link hover:underline"
              >
                {t("View Orders")}
              </Link>
            </p>
          ) : null}
          {deleting ? (
            <div
              role="status"
              className="flex flex-col items-center gap-2 py-4 text-body text-text-2"
            >
              {t("Deleting your account")}
            </div>
          ) : null}
          <div className="mt-auto flex flex-col gap-3 pt-10 md:mt-0 md:pt-0">
            <ButtonGroup fill>
              <Button
                type="submit"
                kind="destructive"
                disabled={!armed}
                loading={deleting}
                data-testid="confirm-delete-all"
              >
                {t("Delete My Account")}
              </Button>
              <Button type="button" kind="secondary" onClick={onKeep}>
                {t("Keep My Account")}
              </Button>
            </ButtonGroup>
          </div>
        </form>
      )}
    </section>
  );
}
