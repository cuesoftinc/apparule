package handler

import (
	"encoding/json"
	"net/http"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// decodeKeys reads a JSON object and hands each key's raw value to set; a
// value set cannot read is a 422 naming the key.
func decodeKeys(w http.ResponseWriter, r *http.Request, set func(key string, raw json.RawMessage) error) bool {
	var raw map[string]json.RawMessage
	if !decode(w, r, &raw) {
		return false
	}
	for k, v := range raw {
		if err := set(k, v); err != nil {
			writeError(w, http.StatusUnprocessableEntity, "validation_failed", "Invalid "+k, nil)
			return false
		}
	}
	return true
}

func decodeEvent(w http.ResponseWriter, r *http.Request) (service.EventInput, bool) {
	in := service.EventInput{Has: map[string]bool{}}
	ok := decodeKeys(w, r, func(k string, v json.RawMessage) error {
		var err error
		switch k {
		case "kind":
			err = json.Unmarshal(v, &in.Kind)
		case "title":
			err = json.Unmarshal(v, &in.Title)
		case "description":
			err = json.Unmarshal(v, &in.Description)
		case "starts_at":
			err = json.Unmarshal(v, &in.StartsAt)
		case "ends_at":
			err = json.Unmarshal(v, &in.EndsAt)
		case "timezone":
			err = json.Unmarshal(v, &in.Timezone)
		case "venue":
			if string(v) != "null" {
				in.Venue = &model.EventVenue{}
				err = json.Unmarshal(v, in.Venue)
			}
		case "online":
			err = json.Unmarshal(v, &in.Online)
		case "guest_list_visible":
			err = json.Unmarshal(v, &in.GuestListVisible)
		case "fashion_week":
			if string(v) != "null" {
				err = json.Unmarshal(v, &in.FashionWeek)
			}
		case "cover_media_id":
			if string(v) != "null" {
				err = json.Unmarshal(v, &in.CoverMediaID)
			}
		case "status":
			err = json.Unmarshal(v, &in.Status)
		default:
			return nil // unknown keys are ignored, as everywhere
		}
		in.Has[k] = err == nil
		return err
	})
	return in, ok
}

func (h *Handlers) Events(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	query := service.EventQuery{FashionWeek: q.Get("fashion_week"), City: q.Get("city"), Q: q.Get("q"), Mine: q.Get("mine") == "1" || q.Get("mine") == "true"}
	for key, dst := range map[string]**time.Time{"from": &query.From, "to": &query.To} {
		if v := q.Get(key); v != "" {
			t, err := time.Parse(time.RFC3339, v)
			if err != nil {
				writeError(w, http.StatusUnprocessableEntity, "validation_failed", key+" must be a date and time", nil)
				return
			}
			*dst = &t
		}
	}
	out, err := h.S.Events(r.Context(), principal(r), query, paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CreateEvent(w http.ResponseWriter, r *http.Request) {
	in, ok := decodeEvent(w, r)
	if !ok {
		return
	}
	out, err := h.S.CreateEvent(r.Context(), principal(r), r.Header.Get("Idempotency-Key"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

// Event serves the page, or the calendar file when the id carries ".ics"
// (ServeMux has no wildcard for a suffix). Signing in is optional.
func (h *Handlers) Event(w http.ResponseWriter, r *http.Request) {
	id := r.PathValue("id")
	if base, ics := icsSuffix(id); ics {
		cal, err := h.S.EventCalendar(r.Context(), principal(r), base)
		if err != nil {
			fail(w, r, err)
			return
		}
		w.Header().Set("Content-Type", "text/calendar; charset=utf-8")
		w.Header().Set("Content-Disposition", `attachment; filename="event.ics"`)
		_, _ = w.Write([]byte(cal))
		return
	}
	out, err := h.S.Event(r.Context(), principal(r), id)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) UpdateEvent(w http.ResponseWriter, r *http.Request) {
	in, ok := decodeEvent(w, r)
	if !ok {
		return
	}
	out, err := h.S.UpdateEvent(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeleteEvent(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteEvent(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) SetRsvp(w http.ResponseWriter, r *http.Request) {
	var in struct {
		State  string `json:"state"`
		Remind *bool  `json:"remind"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetRsvp(r.Context(), principal(r), r.PathValue("id"), in.State, in.Remind)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ClearRsvp(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.ClearRsvp(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) Attendees(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Attendees(r.Context(), principal(r), r.PathValue("id"), r.URL.Query().Get("state"), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) FashionWeeks(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.FashionWeeks(r.Context(), principal(r), paging(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) FashionWeek(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.FashionWeek(r.Context(), principal(r), r.PathValue("slug"))
	h.respond(w, r, http.StatusOK, out, err)
}

func decodeFashionWeek(w http.ResponseWriter, r *http.Request) (service.FashionWeekInput, bool) {
	in := service.FashionWeekInput{Has: map[string]bool{}}
	ok := decodeKeys(w, r, func(k string, v json.RawMessage) error {
		dst := map[string]*string{"slug": &in.Slug, "name": &in.Name, "city": &in.City, "country": &in.Country,
			"starts_on": &in.StartsOn, "ends_on": &in.EndsOn, "source_url": &in.SourceURL, "cover_media_id": &in.CoverMediaID}[k]
		if dst == nil {
			return nil
		}
		err := json.Unmarshal(v, dst)
		in.Has[k] = err == nil
		return err
	})
	return in, ok
}

func (h *Handlers) CreateFashionWeek(w http.ResponseWriter, r *http.Request) {
	in, ok := decodeFashionWeek(w, r)
	if !ok {
		return
	}
	out, err := h.S.CreateFashionWeek(r.Context(), principal(r), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) UpdateFashionWeek(w http.ResponseWriter, r *http.Request) {
	in, ok := decodeFashionWeek(w, r)
	if !ok {
		return
	}
	out, err := h.S.UpdateFashionWeek(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SetFashionWeekPicture(w http.ResponseWriter, r *http.Request) {
	var in struct {
		MediaID string `json:"media_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.SetFashionWeekPicture(r.Context(), principal(r), r.PathValue("id"), r.PathValue("kind"), in.MediaID)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ClearFashionWeekPicture(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.ClearFashionWeekPicture(r.Context(), principal(r), r.PathValue("id"), r.PathValue("kind"))
	h.respond(w, r, http.StatusOK, out, err)
}
