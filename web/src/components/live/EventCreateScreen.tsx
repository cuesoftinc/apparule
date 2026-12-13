"use client";

// Event Create (LV7, pages.md D-7): cover, name, date and time, location,
// country (a searchable list, the host's own country first), fashion week,
// guest list switch (off until turned on), Publish and Save Draft. Organiser and
// designer accounts aged 18 and over (R23, R31). With `editId` the same form
// edits one of the host's events. While the event is being saved the form
// shows as skeleton fields.
import { ButtonGroup } from "@/components/ui/ButtonGroup";
import { FileInput } from "@/components/ui/Input";
import { Pressable } from "@/components/ui/Pressable";
import { FormRow } from "@/components/ui/FormRow";
import { Select } from "@/components/ui/Select";
import { Calendar, Camera, CircleAlert, Users } from "@/components/icons";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AdsTimeDialog } from "@/components/ads/AdsTimeDialog";
import {
  DialogField,
  TextAreaField,
  TextField,
} from "@/components/ui/FormFields";
import { addDaysYmd, labelYmd, ymd } from "@/components/ads/calendar-days";
import { useToasts } from "@/components/dashboard/toast-context";
import { Button } from "@/components/ui/Button";
import { SkeletonBlock } from "@/components/ui/Skeleton";
import { TILE_ASPECT } from "@/components/ui/tile-shape";
import { Switch } from "@/components/ui/Switch";
import { useAuth } from "@/auth/AuthContext";
import { useCountries } from "@/controllers/use-countries";
import { browserRegion } from "@/lib/region";
import { countryOptions, isoCountryCode } from "@/models/entities/reference";
import {
  hostingAccess,
  useCreateEvent,
  useEvent,
  useFashionWeeks,
} from "@/controllers/use-events";
import type { EventItem } from "@/models/entities/live";
import { postsRepo } from "@/models/repositories/posts-repo";
import { SAFETY_STARTING_LINE } from "@/models/repositories/upload";
import { EventDateDialog } from "./EventDateDialog";
import {
  FashionWeekDialog,
  NO_PLACE,
  PlaceDialog,
  placeLabel,
  type Place,
} from "./EventPlaceDialogs";
import clsx from "clsx";
import {
  CREATOR_PICTURE_FORM_GRID,
  CREATOR_TOGGLE_ROW,
  CreatorPage,
  SkeletonField,
  SkeletonToggle,
} from "@/components/create/CreatorPage";
import { PageBody, PageState } from "@/components/dashboard/page-scaffold";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";
import { pickLocale } from "@/i18n/active";
import { tNow } from "@/i18n/marker";

const ZONE = "Africa/Lagos";
const ZONE_OFFSET = "+01:00";
const LENGTH_MS = 3 * 60 * 60 * 1000;

/** New Event opens from the Events page's Host: a drill-in with a back. */
const EVENTS_LIST = { href: "/dashboard/events", label: N_("Back to events") };

function timeLabel(hhmm: string): string {
  const [h, m] = hhmm.split(":").map(Number);
  const hour = h % 12 === 0 ? 12 : h % 12;
  return `${hour}:${String(m).padStart(2, "0")} ${h >= 12 ? "PM" : "AM"}`;
}

function dayLabel(day: string): string {
  const [y, m, d] = day.split("-").map(Number);
  const weekday = new Intl.DateTimeFormat(pickLocale("en-GB"), {
    timeZone: "UTC",
    weekday: "short",
  }).format(new Date(Date.UTC(y, m - 1, d, 12)));
  return `${weekday} ${labelYmd(day)}`;
}

/** The cover picker: the tile shape, as wide as its column. */
const COVER_SHAPE = `${TILE_ASPECT} relative w-full overflow-hidden rounded-2xl`;
const COVER_PICKER = `${COVER_SHAPE} bg-raised`;

/** Saving: the form's own rows as skeletons, row for row (LV7). */
function EventFormSkeleton() {
  const t = useT();
  return (
    <div
      data-testid="event-form-skeleton"
      aria-busy="true"
      className={CREATOR_PICTURE_FORM_GRID}
    >
      <span className="sr-only">{t("Publishing your event")}</span>
      <div data-form-row="picture" className="mt-6 md:mt-0">
        <SkeletonBlock
          className={clsx(COVER_SHAPE, "border border-transparent")}
        />
      </div>
      <div className="flex min-w-0 flex-col">
        <SkeletonField row="name" className="mt-4 md:mt-0" />
        <div
          aria-hidden
          data-form-row="when"
          className="mt-2 grid grid-cols-2 gap-4"
        >
          <SkeletonField row="date" />
          <SkeletonField row="time" />
        </div>
        <SkeletonField row="ends" className="mt-2" />
        <SkeletonField row="description" className="mt-2" />
        <SkeletonField row="place" className="mt-2" />
        <SkeletonField row="country" className="mt-2" />
        <SkeletonField row="week" className="mt-2" />
        <SkeletonToggle row="guests" className="mt-4" />
        <ButtonGroup fill>
          <Button kind="secondary" disabled data-form-row="submit">
            {t("Publish Event")}
          </Button>
          <Button kind="secondary" disabled data-form-row="draft">
            {t("Save Draft")}
          </Button>
        </ButtonGroup>
      </div>
    </div>
  );
}

/** The day (YYYY-MM-DD) and clock (HH:mm) of an instant in the event's zone. */
function zonedParts(iso: string, timeZone: string) {
  const parts = new Intl.DateTimeFormat("en-CA", {
    timeZone,
    hourCycle: "h23",
    year: "numeric",
    month: "2-digit",
    day: "2-digit",
    hour: "2-digit",
    minute: "2-digit",
  }).formatToParts(new Date(iso));
  const get = (type: string) => parts.find((p) => p.type === type)?.value ?? "";
  return {
    day: `${get("year")}-${get("month")}-${get("day")}`,
    time: `${get("hour")}:${get("minute")}`,
  };
}

export function EventCreateScreen({ editId }: { editId?: string } = {}) {
  const t = useT();
  const router = useRouter();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const weeks = useFashionWeeks();
  const countries = useCountries();
  const { publish, save, busy, failure, clear } = useCreateEvent();
  const editing = useEvent(editId ?? null);

  const today = ymd(new Date());
  const [name, setName] = useState("");
  const [day, setDay] = useState(() => addDaysYmd(today, 1));
  const [time, setTime] = useState("19:00");
  /** The clock the event ends at, on its day or the next; null leaves the default length. */
  const [endTime, setEndTime] = useState<string | null>(null);
  const [description, setDescription] = useState("");
  /** An edited event's own end, kept until its date or time is changed. */
  const [fixedEnds, setFixedEnds] = useState<string | null>(null);
  const [place, setPlace] = useState<Place>(NO_PLACE);
  const [weekSlug, setWeekSlug] = useState<string | null>(null);
  const [guestList, setGuestList] = useState(false);
  /** The country the host picked; null follows the default (account country, then the device region). */
  const [countryPick, setCountryPick] = useState<string | null>(null);
  const [cover, setCover] = useState<{
    id: string;
    url: string;
    uploading: boolean;
    /** The safety check is starting after a quiet spell. */
    starting?: boolean;
  } | null>(null);
  const [coverError, setCoverError] = useState(false);
  const [errors, setErrors] = useState<{
    name?: string;
    when?: string;
    country?: string;
  }>({});
  const [open, setOpen] = useState<
    "date" | "time" | "ends" | "place" | "week" | null
  >(null);
  const picker = useRef<HTMLInputElement>(null);

  const [filled, setFilled] = useState(false);
  const loaded = editing.state.status === "ready" ? editing.state.data : null;
  if (loaded && !filled) {
    setFilled(true);
    const parts = zonedParts(loaded.starts_at, ZONE);
    setName(loaded.title);
    setDay(parts.day);
    setTime(parts.time);
    setEndTime(zonedParts(loaded.ends_at, ZONE).time);
    setFixedEnds(loaded.ends_at);
    setDescription(loaded.description ?? "");
    setPlace(
      loaded.online || !loaded.venue
        ? { online: loaded.online, venue: NO_PLACE.venue }
        : { online: false, venue: loaded.venue },
    );
    setWeekSlug(loaded.fashion_week?.slug ?? null);
    setGuestList(loaded.guest_list_visible === true);
    if (loaded.venue?.country)
      setCountryPick(isoCountryCode(loaded.venue.country));
    if (loaded.cover_url) {
      setCover({ id: "", url: loaded.cover_url, uploading: false });
    }
  }

  const week =
    weeks.state.status === "ready"
      ? weeks.state.data.find((w) => w.slug === weekSlug)
      : undefined;

  const country =
    countryPick ??
    (isoCountryCode(account?.profile_location?.country ?? "") ||
      browserRegion() ||
      "");

  const access = hostingAccess(account);
  const loadingEdit =
    editId !== undefined && editing.state.status === "loading";
  const notYours = editId !== undefined && loaded !== null && !loaded.is_host;
  if (access !== "allowed" || notYours) {
    return (
      <CreatorPage
        testId="event-create"
        state="denied"
        title={editId ? t("Edit Event") : t("New Event")}
        drillIn={EVENTS_LIST}
      >
        <PageState>
          <AdsStateMessage
            bodyClassName="max-w-[280px]"
            kind="denied"
            icon={Calendar}
            title={
              notYours
                ? t("This isn't your event")
                : access === "minor"
                  ? t("Hosting is for accounts aged 18 and over")
                  : t("Events are for organisers and designers")
            }
            body={
              notYours
                ? t("Only the host can edit it.")
                : access === "minor"
                  ? t("You can still go to events.")
                  : t(
                      "Turn on the Organiser role in Settings to host events. You can still go to them.",
                    )
            }
            actionLabel={t("Browse Events")}
            actionHref="/dashboard/events"
          />
        </PageState>
      </CreatorPage>
    );
  }

  const pickCover = async (file: File | undefined) => {
    if (!file) return;
    setCoverError(false);
    setCover({ id: "", url: URL.createObjectURL(file), uploading: true });
    try {
      const media = await postsRepo.uploadMedia(file, {
        kind: "event_cover",
        onSafetyCheckStarting: () =>
          setCover((c) => (c ? { ...c, starting: true } : c)),
      });
      setCover({ id: media.id, url: media.url, uploading: false });
    } catch {
      setCover(null);
      setCoverError(true);
    }
  };

  const startsAt = () => new Date(`${day}T${time}:00${ZONE_OFFSET}`);
  const endsAt = () => {
    if (fixedEnds) return new Date(fixedEnds);
    const starts = startsAt();
    if (endTime === null) return new Date(starts.getTime() + LENGTH_MS);
    const ends = new Date(`${day}T${endTime}:00${ZONE_OFFSET}`);
    return ends.getTime() > starts.getTime()
      ? ends
      : new Date(ends.getTime() + 24 * 60 * 60 * 1000);
  };

  const endsAtClock = () =>
    zonedParts(new Date(startsAt().getTime() + LENGTH_MS).toISOString(), ZONE)
      .time;

  const submit = async (asDraft: boolean) => {
    clear();
    const next: { name?: string; when?: string; country?: string } = {};
    if (name.trim() === "") next.name = "Add an event name";
    if (startsAt().getTime() <= Date.now()) {
      next.when = "Pick a time in the future";
    }
    if (!place.online && country === "") next.country = N_("Choose a country");
    setErrors(next);
    if (next.name || next.when || next.country) return;
    const starts = startsAt();
    const body = {
      kind: week ? ("fashion_week" as const) : ("runway_show" as const),
      title: name.trim(),
      starts_at: starts.toISOString(),
      ends_at: endsAt().toISOString(),
      description: description.trim(),
      timezone: ZONE,
      online: place.online,
      venue: place.online ? undefined : { ...place.venue, country },
      fashion_week: week?.slug,
      cover_media_id: cover?.id || undefined,
      guest_list_visible: guestList,
    };
    const saved: EventItem | null = editId
      ? await save(editId, body, !asDraft && loaded?.status === "draft")
      : await publish(body, asDraft);
    if (saved) {
      showToast({
        kind: "success",
        message: asDraft
          ? tNow("Draft saved")
          : editId && loaded?.status !== "draft"
            ? tNow("Event saved")
            : tNow("Event published"),
      });
      router.push(
        asDraft ? "/dashboard/events/mine" : `/dashboard/events/${saved.id}`,
      );
    }
  };

  const nameError =
    errors.name ?? (failure?.field === "title" ? failure.message : undefined);
  const whenError =
    errors.when ??
    (failure?.field === "starts_at" ? failure.message : undefined);
  const countryError = errors.country;
  const problems = [nameError, whenError, countryError].filter(
    Boolean,
  ) as string[];
  const summary =
    problems.length > 0
      ? {
          title: t(
            problems.length === 1
              ? "Fix 1 thing to publish"
              : "Fix {count} things to publish",
            { count: problems.length },
          ),
          body: [
            nameError ? "Add an event name" : null,
            whenError ? "pick a date that is in the future" : null,
            countryError ? "choose a country" : null,
          ]
            .filter(Boolean)
            .join(" and ")
            .replace(/^./, (c) => c.toUpperCase())
            .concat("."),
        }
      : failure && !failure.field
        ? {
            title: failure.message,
            body: N_("Check your connection and try again."),
          }
        : null;

  return (
    <CreatorPage
      testId="event-create"
      state={busy || loadingEdit ? "saving" : "ready"}
      title={editId ? t("Edit Event") : t("New Event")}
      drillIn={EVENTS_LIST}
    >
      <PageBody className="px-page pb-10 md:px-0 md:pb-0">
        {busy || loadingEdit ? (
          <EventFormSkeleton />
        ) : (
          <form
            className={CREATOR_PICTURE_FORM_GRID}
            noValidate
            onSubmit={(e) => {
              e.preventDefault();
              void submit(false);
            }}
          >
            {summary ? (
              <div
                role="alert"
                data-testid="event-form-summary"
                className="mt-2 flex items-center gap-3 border-b border-border pb-3 md:mt-0 md:col-span-2 md:mb-6"
              >
                <CircleAlert
                  size={22}
                  className="shrink-0 text-error"
                  aria-hidden
                />
                <div>
                  <p className="text-body font-semibold text-text">
                    {summary.title}
                  </p>
                  <p className="text-caption text-text-2">{summary.body}</p>
                </div>
              </div>
            ) : null}
            <FileInput
              ref={picker}
              accept="image/jpeg,image/png,image/webp"
              hidden
              data-testid="event-cover-input"
              onChange={(e) => {
                void pickCover(e.target.files?.[0]);
                e.target.value = "";
              }}
            />
            <div className="flex min-w-0 flex-col">
              <Pressable
                type="button"
                data-form-row="picture"
                onClick={() => picker.current?.click()}
                className={clsx(
                  COVER_PICKER,
                  "mt-6 flex cursor-pointer md:mt-0 flex-col items-center justify-center gap-2 border border-dashed border-line-strong text-center text-body font-semibold text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:ring-2 focus-visible:ring-accent motion-reduce:transition-none",
                  cover && "border-solid border-transparent",
                )}
              >
                {cover ? (
                  <span className="absolute inset-0 size-full overflow-hidden bg-raised">
                    <Image
                      src={cover.url}
                      alt=""
                      fill
                      sizes="(max-width: 899px) 100vw, 380px"
                      className="object-cover"
                      unoptimized
                    />
                  </span>
                ) : (
                  <Camera
                    size={22}
                    className="shrink-0 text-text"
                    aria-hidden
                  />
                )}
                <span
                  className={clsx(
                    cover &&
                      "absolute bottom-3 start-3 rounded-pill bg-media-pill px-3 py-1.5 text-caption text-on-media",
                  )}
                >
                  {cover
                    ? cover.uploading
                      ? cover.starting
                        ? SAFETY_STARTING_LINE
                        : t("Uploading…")
                      : t("Change Cover Photo")
                    : t("Add Cover Photo")}
                </span>
              </Pressable>
              {coverError ? (
                <p role="alert" className="mt-1 text-caption text-error">
                  {t("Couldn’t upload this photo")}
                </p>
              ) : null}
            </div>
            <div className="flex min-w-0 flex-col">
              <div data-form-row="name" className="mt-4 md:mt-0">
                <TextField
                  label={t("Event Name")}
                  value={name}
                  maxLength={120}
                  error={nameError}
                  onChange={(e) => {
                    setName(e.target.value);
                    setErrors((x) => ({ ...x, name: undefined }));
                  }}
                />
              </div>
              <div data-form-row="when" className="mt-2 grid grid-cols-2 gap-4">
                <DialogField
                  label={t("Date")}
                  value={dayLabel(day)}
                  onOpen={() => setOpen("date")}
                  error={whenError}
                />
                <DialogField
                  label={t("Time")}
                  value={timeLabel(time)}
                  onOpen={() => setOpen("time")}
                />
              </div>
              <div data-form-row="ends" className="mt-2">
                <DialogField
                  label={t("Ends")}
                  value={timeLabel(endTime ?? endsAtClock())}
                  onOpen={() => setOpen("ends")}
                />
              </div>
              <div data-form-row="description" className="mt-2">
                <TextAreaField
                  label={t("Description (Optional)")}
                  value={description}
                  maxLength={2000}
                  onChange={(e) => setDescription(e.target.value)}
                />
              </div>
              <div data-form-row="place" className="mt-2">
                <DialogField
                  label={t("Location")}
                  value={placeLabel(place) || "Choose"}
                  onOpen={() => setOpen("place")}
                />
              </div>
              {place.online ? null : (
                <div data-form-row="country" className="mt-2">
                  <FormRow
                    label={t("Country")}
                    error={countryError ? t(countryError) : undefined}
                  >
                    <Select
                      searchable
                      aria-label={t("Country")}
                      options={countryOptions(countries, country)}
                      value={country || undefined}
                      placeholder={t("Select a country")}
                      error={countryError ? t(countryError) : undefined}
                      onValueChange={(code) => {
                        setCountryPick(code);
                        setErrors((x) => ({ ...x, country: undefined }));
                      }}
                    />
                  </FormRow>
                </div>
              )}
              <div data-form-row="week" className="mt-2">
                <DialogField
                  label={t("Fashion Week (Optional)")}
                  value={week?.name ?? "Choose"}
                  onOpen={() => setOpen("week")}
                />
              </div>
              <div
                data-toggle-row=""
                data-form-row="guests"
                className={clsx(CREATOR_TOGGLE_ROW, "mt-4")}
              >
                <Users size={22} className="shrink-0 text-text" aria-hidden />
                <span className="flex-1 text-body text-text">
                  {t("Show Guest List")}
                </span>
                <Switch
                  aria-label={t("Show Guest List")}
                  checked={guestList}
                  onCheckedChange={setGuestList}
                />
              </div>
              <ButtonGroup fill>
                <Button type="submit" data-form-row="submit">
                  {editId && loaded?.status !== "draft"
                    ? t("Save Event")
                    : t("Publish Event")}
                </Button>
                {editId && loaded?.status !== "draft" ? null : (
                  <Button
                    kind="secondary"
                    data-form-row="draft"
                    onClick={() => void submit(true)}
                  >
                    {t("Save Draft")}
                  </Button>
                )}
              </ButtonGroup>
            </div>
          </form>
        )}
      </PageBody>
      <EventDateDialog
        open={open === "date"}
        onOpenChange={(o) => setOpen(o ? "date" : null)}
        value={day}
        today={today}
        onApply={(d) => {
          setFixedEnds(null);
          setDay(d);
          setErrors((x) => ({ ...x, when: undefined }));
        }}
      />
      <AdsTimeDialog
        open={open === "time"}
        onOpenChange={(o) => setOpen(o ? "time" : null)}
        value={time}
        onApply={(t) => {
          setFixedEnds(null);
          setTime(t);
          setErrors((x) => ({ ...x, when: undefined }));
        }}
      />
      <AdsTimeDialog
        open={open === "ends"}
        onOpenChange={(o) => setOpen(o ? "ends" : null)}
        value={endTime ?? endsAtClock()}
        onApply={(t) => {
          setFixedEnds(null);
          setEndTime(t);
        }}
      />
      <PlaceDialog
        open={open === "place"}
        onOpenChange={(o) => setOpen(o ? "place" : null)}
        value={place}
        onApply={setPlace}
      />
      <FashionWeekDialog
        open={open === "week"}
        onOpenChange={(o) => setOpen(o ? "week" : null)}
        weeks={weeks.state.status === "ready" ? weeks.state.data : []}
        value={weekSlug}
        onSelect={setWeekSlug}
      />
    </CreatorPage>
  );
}
