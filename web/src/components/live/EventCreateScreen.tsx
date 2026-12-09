"use client";

// Event Create (LV7, pages.md D-7): cover, name, date and time, location,
// fashion week, guest list switch and Publish. Designer accounts only. While
// the event is being saved the form shows as skeleton fields.
import { Calendar, Camera, CircleAlert, Users } from "lucide-react";
import Image from "next/image";
import { useRouter } from "next/navigation";
import { useRef, useState } from "react";
import { AdsHeader } from "@/components/ads/AdsHeader";
import { AdsStateMessage } from "@/components/ads/AdsStateMessage";
import { AdsTimeDialog } from "@/components/ads/AdsTimeDialog";
import { DialogField, LineInput } from "@/components/ads/AdsFields";
import { addDaysYmd, labelYmd, ymd } from "@/components/ads/calendar-days";
import { useToasts } from "@/components/dashboard/toast-context";
import { Button } from "@/components/ui/Button";
import { Skeleton, SkeletonBlock } from "@/components/ui/Skeleton";
import { Switch } from "@/components/ui/Switch";
import { useAuth } from "@/auth/AuthContext";
import { useCreateEvent, useFashionWeeks } from "@/controllers/use-events";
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
import { LiveColumn } from "./live-parts";

const ZONE = "Africa/Lagos";
const ZONE_OFFSET = "+01:00";
const LENGTH_MS = 3 * 60 * 60 * 1000;

function timeLabel(hhmm: string): string {
  const [h, m] = hhmm.split(":").map(Number);
  const hour = h % 12 === 0 ? 12 : h % 12;
  return `${hour}:${String(m).padStart(2, "0")} ${h >= 12 ? "PM" : "AM"}`;
}

function dayLabel(day: string): string {
  const [y, m, d] = day.split("-").map(Number);
  const weekday = new Intl.DateTimeFormat("en-GB", {
    timeZone: "UTC",
    weekday: "short",
  }).format(new Date(Date.UTC(y, m - 1, d, 12)));
  return `${weekday} ${labelYmd(day)}`;
}

function FormSkeleton() {
  return (
    <div aria-hidden data-testid="event-form-skeleton" className="mt-6">
      <Skeleton kind="media" className="h-12 rounded-card" />
      {[0, 1, 2].map((i) => (
        <div key={i} className="mt-4">
          <SkeletonBlock className="h-2 w-[50px] rounded-pill" />
          <SkeletonBlock className="mt-3 h-6 rounded-card" />
        </div>
      ))}
      <SkeletonBlock className="mt-4 h-2 w-[50px] rounded-pill" />
      <SkeletonBlock className="mt-3 h-6 rounded-card" />
    </div>
  );
}

export function EventCreateScreen() {
  const router = useRouter();
  const { account } = useAuth();
  const { showToast } = useToasts();
  const weeks = useFashionWeeks();
  const { publish, busy, failure, clear } = useCreateEvent();

  const today = ymd(new Date());
  const [name, setName] = useState("");
  const [day, setDay] = useState(() => addDaysYmd(today, 1));
  const [time, setTime] = useState("19:00");
  const [place, setPlace] = useState<Place>(NO_PLACE);
  const [weekSlug, setWeekSlug] = useState<string | null>(null);
  const [guestList, setGuestList] = useState(true);
  const [cover, setCover] = useState<{
    id: string;
    url: string;
    uploading: boolean;
    /** The safety check is starting after a quiet spell. */
    starting?: boolean;
  } | null>(null);
  const [coverError, setCoverError] = useState(false);
  const [errors, setErrors] = useState<{ name?: string; when?: string }>({});
  const [open, setOpen] = useState<"date" | "time" | "place" | "week" | null>(
    null,
  );
  const picker = useRef<HTMLInputElement>(null);

  const week =
    weeks.state.status === "ready"
      ? weeks.state.data.find((w) => w.slug === weekSlug)
      : undefined;

  if (!account?.designer.enabled) {
    return (
      <LiveColumn testId="event-create" state="denied">
        <AdsHeader
          title="New Event"
          backHref="/dashboard/events"
          backLabel="Back to events"
        />
        <AdsStateMessage
          bodyClassName="max-w-[280px]"
          kind="denied"
          icon={Calendar}
          className="my-auto"
          title="Events are for designers"
          body="Designer accounts and staff can host events. You can still go to them."
          actionLabel="Browse Events"
          actionHref="/dashboard/events"
        />
      </LiveColumn>
    );
  }

  const pickCover = async (file: File | undefined) => {
    if (!file) return;
    setCoverError(false);
    setCover({ id: "", url: URL.createObjectURL(file), uploading: true });
    try {
      const media = await postsRepo.uploadMedia(file, {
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

  const submit = async () => {
    clear();
    const next: { name?: string; when?: string } = {};
    if (name.trim() === "") next.name = "Add an event name";
    if (startsAt().getTime() <= Date.now()) {
      next.when = "Pick a time in the future";
    }
    setErrors(next);
    if (next.name || next.when) return;
    const starts = startsAt();
    const saved = await publish({
      kind: week ? "fashion_week" : "runway_show",
      title: name.trim(),
      starts_at: starts.toISOString(),
      ends_at: new Date(starts.getTime() + LENGTH_MS).toISOString(),
      timezone: ZONE,
      online: place.online,
      venue: place.online ? undefined : place.venue,
      fashion_week: week?.slug,
      cover_media_id: cover?.id || undefined,
      guest_list_visible: guestList,
    });
    if (saved) {
      showToast({ kind: "success", message: "Event published" });
      router.push(`/dashboard/events/${saved.id}`);
    }
  };

  const nameError =
    errors.name ?? (failure?.field === "title" ? failure.message : undefined);
  const whenError =
    errors.when ??
    (failure?.field === "starts_at" ? failure.message : undefined);
  const problems = [nameError, whenError].filter(Boolean) as string[];
  const summary =
    problems.length > 0
      ? {
          title: `Fix ${problems.length} ${problems.length === 1 ? "thing" : "things"} to publish`,
          body: [
            nameError ? "Add an event name" : null,
            whenError ? "pick a date that is in the future" : null,
          ]
            .filter(Boolean)
            .join(" and ")
            .replace(/^./, (c) => c.toUpperCase())
            .concat("."),
        }
      : failure && !failure.field
        ? {
            title: failure.message,
            body: "Check your connection and try again.",
          }
        : null;

  return (
    <LiveColumn testId="event-create" state={busy ? "saving" : "ready"}>
      <AdsHeader
        title="New Event"
        backHref="/dashboard/events"
        backLabel="Back to events"
      />
      {busy ? (
        <>
          <FormSkeleton />
          <Button kind="tonal" className="mt-6 w-full" disabled>
            Publish Event
          </Button>
        </>
      ) : (
        <form
          noValidate
          onSubmit={(e) => {
            e.preventDefault();
            void submit();
          }}
        >
          {summary ? (
            <div
              role="alert"
              data-testid="event-form-summary"
              className="mt-2 flex items-center gap-3 border-b border-border px-3 pb-3"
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
          <input
            ref={picker}
            type="file"
            accept="image/jpeg,image/png,image/webp"
            hidden
            data-testid="event-cover-input"
            onChange={(e) => {
              void pickCover(e.target.files?.[0]);
              e.target.value = "";
            }}
          />
          <button
            type="button"
            onClick={() => picker.current?.click()}
            className="mt-6 flex h-[60px] w-full cursor-pointer items-center gap-3 border-b border-border text-left text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed motion-reduce:transition-none"
          >
            {cover ? (
              <span className="relative size-10 shrink-0 overflow-hidden rounded-card bg-raised">
                <Image
                  src={cover.url}
                  alt=""
                  fill
                  sizes="40px"
                  className="object-cover"
                  unoptimized
                />
              </span>
            ) : (
              <Camera size={22} className="shrink-0 text-text" aria-hidden />
            )}
            {cover
              ? cover.uploading
                ? cover.starting
                  ? SAFETY_STARTING_LINE
                  : "Uploading…"
                : "Change Cover Photo"
              : "Add Cover Photo"}
          </button>
          {coverError ? (
            <p role="alert" className="mt-1 text-caption text-error">
              Couldn&rsquo;t upload this photo
            </p>
          ) : null}
          <LineInput
            valueSize="md"
            className="mt-4"
            label="Event Name"
            value={name}
            maxLength={120}
            error={nameError}
            onChange={(e) => {
              setName(e.target.value);
              setErrors((x) => ({ ...x, name: undefined }));
            }}
          />
          <div className="mt-2 grid grid-cols-2 gap-4">
            <DialogField
              valueSize="md"
              label="Date"
              value={dayLabel(day)}
              onOpen={() => setOpen("date")}
              error={whenError}
            />
            <DialogField
              valueSize="md"
              label="Time"
              value={timeLabel(time)}
              onOpen={() => setOpen("time")}
            />
          </div>
          <DialogField
            valueSize="md"
            className="mt-2"
            label="Location"
            value={placeLabel(place) || "Choose"}
            onOpen={() => setOpen("place")}
          />
          <DialogField
            valueSize="md"
            className="mt-2"
            label="Fashion Week (Optional)"
            value={week?.name ?? "Choose"}
            onOpen={() => setOpen("week")}
          />
          <div className="mt-4 flex items-center gap-3 px-4 py-3">
            <Users size={22} className="shrink-0 text-text" aria-hidden />
            <span className="flex-1 text-body text-text">Show guest list</span>
            <Switch
              aria-label="Show guest list"
              checked={guestList}
              onCheckedChange={setGuestList}
            />
          </div>
          <Button type="submit" className="mt-6 w-full">
            Publish Event
          </Button>
        </form>
      )}
      <EventDateDialog
        open={open === "date"}
        onOpenChange={(o) => setOpen(o ? "date" : null)}
        value={day}
        today={today}
        onApply={(d) => {
          setDay(d);
          setErrors((x) => ({ ...x, when: undefined }));
        }}
      />
      <AdsTimeDialog
        open={open === "time"}
        onOpenChange={(o) => setOpen(o ? "time" : null)}
        value={time}
        onApply={(t) => {
          setTime(t);
          setErrors((x) => ({ ...x, when: undefined }));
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
    </LiveColumn>
  );
}
