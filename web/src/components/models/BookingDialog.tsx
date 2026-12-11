"use client";

// Book a model (R24): dates from the designed date dialog, an optional event,
// a note and an optional rate offer. A clash with an accepted booking comes
// back as the date_taken message in the dialog.
import { Pressable } from "@/components/ui/Pressable";
import { CalendarDays } from "@/components/icons";
import { useState } from "react";
import { labelYmd, ymd } from "@/components/ads/calendar-days";
import { EventDateDialog } from "@/components/live/EventDateDialog";
import { Banner } from "@/components/ui/Banner";
import { Button } from "@/components/ui/Button";
import { Input } from "@/components/ui/Input";
import { Select } from "@/components/ui/Select";
import { Sheet } from "@/components/ui/Sheet";
import { useBookingRequest } from "@/controllers/use-bookings";
import { useEvents } from "@/controllers/use-events";
import { inputToMinor } from "@/lib/format";
import type { ModelBooking } from "@/models/entities/modelling";
import { useT } from "@/i18n/I18nProvider";
import { N_ } from "@/i18n/marker";

const NO_EVENT = "none";
const FIELD =
  "flex h-11 w-full cursor-pointer items-center gap-2 rounded-card border border-border bg-bg-elev px-3 text-start text-body text-text transition-colors duration-120 ease-standard hover:bg-hover active:bg-pressed focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-accent motion-reduce:transition-none";

function DateField({
  label,
  value,
  onOpen,
}: {
  label: string;
  value: string;
  onOpen: () => void;
}) {
  return (
    <div className="flex min-w-0 flex-1 flex-col gap-1">
      <span className="text-micro font-semibold text-text">{label}</span>
      <Pressable type="button" onClick={onOpen} className={FIELD}>
        <CalendarDays size={18} className="shrink-0 text-text-2" aria-hidden />
        <span className="truncate">{labelYmd(value)}</span>
      </Pressable>
    </div>
  );
}

export function BookingDialog({
  open,
  onOpenChange,
  username,
  displayName,
  currency,
  onBooked,
}: {
  open: boolean;
  onOpenChange: (open: boolean) => void;
  username: string;
  displayName: string;
  /** The requester's own currency for the rate offer; null hides the offer. */
  currency: string | null;
  onBooked: (booking: ModelBooking) => void;
}) {
  const t = useT();
  const today = ymd(new Date());
  const [start, setStart] = useState(today);
  const [end, setEnd] = useState(today);
  const [picking, setPicking] = useState<"start" | "end" | null>(null);
  const [eventId, setEventId] = useState(NO_EVENT);
  const [note, setNote] = useState("");
  const [offer, setOffer] = useState("");
  const { send, busy, failure, clear } = useBookingRequest(username);
  const events = useEvents({ kind: "all" });

  const [wasOpen, setWasOpen] = useState(open);
  if (open !== wasOpen) {
    setWasOpen(open);
    if (open) {
      setStart(today);
      setEnd(today);
      setEventId(NO_EVENT);
      setNote("");
      setOffer("");
      clear();
    }
  }

  const mine =
    events.state.status === "ready"
      ? events.state.data.filter((e) => e.is_host)
      : [];

  async function submit() {
    const minor =
      currency === null || offer.trim() === ""
        ? null
        : inputToMinor(offer, currency);
    const booking = await send({
      starts_on: start,
      ends_on: end < start ? start : end,
      event_id: eventId === NO_EVENT ? null : eventId,
      note: note.trim(),
      rate_offer_minor: minor,
      currency: minor === null ? null : currency,
    });
    if (booking) {
      onOpenChange(false);
      onBooked(booking);
    }
  }

  return (
    <>
      <Sheet
        open={open}
        onOpenChange={onOpenChange}
        title={t("Book {displayName}", { displayName: displayName })}
        centered
        size="narrow"
      >
        <form
          data-testid="booking-dialog"
          className="flex flex-col gap-4"
          onSubmit={(event) => {
            event.preventDefault();
            void submit();
          }}
        >
          {failure ? (
            <div data-testid="booking-failure" data-code={failure.code ?? ""}>
              <Banner tone="warn">{failure.message}</Banner>
            </div>
          ) : null}
          <div className="flex gap-3">
            <DateField
              label={t("From")}
              value={start}
              onOpen={() => setPicking("start")}
            />
            <DateField
              label={t("To")}
              value={end < start ? start : end}
              onOpen={() => setPicking("end")}
            />
          </div>
          {mine.length > 0 ? (
            <div className="flex flex-col gap-1">
              <span className="text-micro font-semibold text-text">
                {t("Event (Optional)")}
              </span>
              <Select
                aria-label={t("Event")}
                value={eventId}
                onValueChange={setEventId}
                options={[
                  { value: NO_EVENT, label: N_("No event") },
                  ...mine.map((e) => ({ value: e.id, label: e.title })),
                ]}
              />
            </div>
          ) : null}
          <div className="flex flex-col gap-1">
            <span className="text-micro font-semibold text-text">
              {t("Note")}
            </span>
            <Input
              kind="textarea"
              aria-label={t("Note")}
              maxLength={500}
              placeholder={t("Tell them about the work")}
              value={note}
              onChange={(event) => setNote(event.target.value)}
            />
          </div>
          {currency ? (
            <div className="flex flex-col gap-1">
              <span className="text-micro font-semibold text-text">
                {t("Rate Offer (Optional)")}
              </span>
              <Input
                kind="currency"
                currency={currency}
                inputMode="decimal"
                aria-label={t("Rate offer")}
                placeholder="0"
                value={offer}
                onChange={(event) => setOffer(event.target.value)}
              />
            </div>
          ) : null}
          <Button
            type="submit"
            loading={busy}
            className="w-full"
            data-testid="booking-send"
          >
            {t("Send Request")}
          </Button>
        </form>
      </Sheet>
      <EventDateDialog
        open={picking !== null}
        onOpenChange={(next) => !next && setPicking(null)}
        value={picking === "end" ? (end < start ? start : end) : start}
        today={picking === "end" ? start : today}
        onApply={(day) => {
          if (picking === "start") {
            setStart(day);
            if (end < day) setEnd(day);
          } else {
            setEnd(day);
          }
        }}
      />
    </>
  );
}
