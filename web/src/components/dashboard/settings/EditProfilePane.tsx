"use client";

// Edit Profile (B7, C9): name, username and, for designers, the bio. The
// username can change once in 30 days; the bio is designer-scoped.
import clsx from "clsx";
import { useState } from "react";
import { useRouter } from "next/navigation";
import { ApiError } from "@/lib/api";
import { profileAddress } from "@/lib/profile-address";
import { Avatar } from "@/components/ui/Avatar";
import { Button } from "@/components/ui/Button";
import { useToasts } from "../toast-context";
import {
  FormSkeleton,
  LineField,
  lineInputClass,
  PaneError,
  PaneHeader,
  PANE_FORM,
} from "./PaneParts";
import { SETTINGS_HOME } from "./settings-nav";
import { useSettingsData } from "./settings-context";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const BIO_MAX = 300;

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

  const shownName = name ?? account?.display_name ?? "";
  const shownUsername = username ?? account?.username ?? "";
  const shownBio = bio ?? account?.bio ?? "";
  const designer = account?.designer.enabled ?? false;
  const dirty =
    account !== null &&
    (shownName !== account.display_name ||
      shownUsername !== account.username ||
      (designer && shownBio !== (account.bio ?? "")));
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
        ...(designer ? { bio: shownBio } : {}),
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
      <PaneHeader
        title={t("Edit Profile")}
        onBack={() => router.push(SETTINGS_HOME)}
        hideBackOnWide
      />
      {loading ? (
        <FormSkeleton
          avatar
          fields={designer ? ["line", "helper", "tall"] : ["line", "helper"]}
        />
      ) : error || !account ? (
        <PaneError
          title={t("Couldn't load your profile")}
          onRetry={() => void reload()}
        />
      ) : (
        <form
          className={clsx(
            "flex flex-col gap-3 px-4 pb-8 pt-2 md:pt-6",
            PANE_FORM,
          )}
          onSubmit={(e) => {
            e.preventDefault();
            if (dirty && valid && !saving) void save();
          }}
        >
          <div className="py-2">
            <Avatar
              size={96}
              src={account.avatar_url}
              name={account.display_name}
            />
          </div>
          <LineField label={t("Name")}>
            {({ id }) => (
              <input
                id={id}
                value={shownName}
                maxLength={60}
                autoComplete="name"
                onChange={(e) => setName(e.target.value)}
                className={lineInputClass()}
              />
            )}
          </LineField>
          <LineField
            label={t("Username")}
            helper={profileAddress(shownUsername)}
            error={problem?.includes("username") ? problem : undefined}
          >
            {({ id, describedBy }) => (
              <input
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
                className={lineInputClass(
                  Boolean(problem?.includes("username")),
                )}
              />
            )}
          </LineField>
          {designer ? (
            <LineField label={t("Bio")}>
              {({ id }) => (
                <textarea
                  id={id}
                  value={shownBio}
                  maxLength={BIO_MAX}
                  rows={2}
                  onChange={(e) => setBio(e.target.value)}
                  className={`${lineInputClass()} h-auto min-h-14 resize-none py-4`}
                />
              )}
            </LineField>
          ) : null}
          {problem && !problem.includes("username") ? (
            <p role="alert" className="text-caption text-error">
              {problem}
            </p>
          ) : null}
          <Button
            type="submit"
            kind="gradient-primary"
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
