"use client";

// Edit Profile (B7, C9): name, username and bio. The username can change
// once in 30 days.
import { PageHeader } from "@/components/dashboard/page-scaffold";
import { Field } from "@/components/ui/FormRow";
import { Input } from "@/components/ui/Input";
import clsx from "clsx";
import { useState, useSyncExternalStore } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api";
import { liveHost, profileAddress } from "@/lib/profile-address";
import { Button } from "@/components/ui/Button";
import { useToasts } from "../toast-context";
import { PaneFormSkeleton, PANE_FORM } from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { ProfilePhotoField } from "./ProfilePhotoField";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { ErrorState } from "@/components/ui/ErrorState";

const BIO_MAX = 300;

const noSubscription = () => () => {};

export function EditProfilePane() {
  const t = useT();
  const { account, loading, error, reload, updateAccount } = useSettingsData();
  const router = useRouter();
  const { showToast } = useToasts();
  const [name, setName] = useState<string | null>(null);
  const [username, setUsername] = useState<string | null>(null);
  const [bio, setBio] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);
  const [problem, setProblem] = useState<string | null>(null);
  const host = useSyncExternalStore(
    noSubscription,
    () => liveHost(window.location),
    () => null,
  );

  const shownName = name ?? account?.display_name ?? "";
  const shownUsername = username ?? account?.username ?? "";
  const shownBio = bio ?? account?.bio ?? "";
  const dirty =
    account !== null &&
    (shownName !== account.display_name ||
      shownUsername !== account.username ||
      shownBio !== (account.bio ?? ""));
  const valid = shownName.trim().length > 0 && shownUsername.trim().length >= 3;

  const save = async () => {
    if (!account) return;
    setSaving(true);
    setProblem(null);
    try {
      await updateAccount({
        display_name: shownName.trim(),
        ...(shownUsername !== account.username
          ? { username: shownUsername.trim() }
          : {}),
        ...(shownBio !== (account.bio ?? "") ? { bio: shownBio } : {}),
      });
      setName(null);
      setUsername(null);
      setBio(null);
      showToast({ kind: "success", message: N_("Profile saved") });
    } catch (e) {
      setProblem(
        e instanceof ApiError && e.code === "name_taken"
          ? "That username is taken."
          : e instanceof ApiError && e.code === "rename_too_soon"
            ? "You can change your username once every 30 days."
            : e instanceof ApiError && e.code === "validation_failed"
              ? e.message
              : "Couldn't save your profile. Try again.",
      );
    } finally {
      setSaving(false);
    }
  };

  return (
    <section
      aria-label={t("Edit Profile")}
      className="flex min-w-0 flex-1 flex-col"
      data-testid="profile-pane"
    >
      <PageHeader
        title={t("Edit Profile")}
        back={{ onBack: () => router.push(SETTINGS_HOME), hideFrom: "split" }}
        headingLevel={2}
      />
      {loading ? (
        <PaneFormSkeleton avatar boxed fields={["line", "helper", "tall"]} />
      ) : error || !account ? (
        <ErrorState
          fill
          title={t("Couldn't load your profile")}
          onRetry={() => void reload()}
        />
      ) : (
        <form
          className={clsx(
            "flex flex-col gap-3 px-page pb-8 pt-0 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (dirty && valid && !saving) void save();
          }}
        >
          <ProfilePhotoField account={account} save={updateAccount} />
          <Field label={t("Name")}>
            {({ id }) => (
              <Input
                id={id}
                value={shownName}
                maxLength={60}
                autoComplete="name"
                onChange={(e) => setName(e.target.value)}
              />
            )}
          </Field>
          <Field
            label={t("Username")}
            helper={profileAddress(shownUsername, host ?? undefined)}
            error={problem?.includes("username") ? problem : undefined}
          >
            {({ id, describedBy }) => (
              <Input
                id={id}
                aria-describedby={describedBy}
                value={shownUsername}
                maxLength={30}
                autoComplete="username"
                autoCapitalize="none"
                spellCheck={false}
                onChange={(e) => {
                  setProblem(null);
                  setUsername(e.target.value.toLowerCase());
                }}
                invalid={Boolean(problem?.includes("username"))}
              />
            )}
          </Field>
          <Field label={t("Bio")}>
            {({ id }) => (
              <Input
                kind="textarea"
                counter={false}
                id={id}
                value={shownBio}
                maxLength={BIO_MAX}
                rows={2}
                onChange={(e) => setBio(e.target.value)}
              />
            )}
          </Field>
          {problem && !problem.includes("username") ? (
            <p role="alert" className="text-caption text-error">
              {problem}
            </p>
          ) : null}
          <Button
            type="submit"
            kind="primary"
            disabled={!dirty || !valid}
            loading={saving}
            className="w-full"
          >
            {t("Save Changes")}
          </Button>
        </form>
      )}
    </section>
  );
}
