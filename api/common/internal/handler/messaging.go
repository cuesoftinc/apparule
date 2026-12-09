package handler

import (
	"encoding/json"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Messages (api.md §2.8): thin handlers over the messaging service.

func queryLimit(r *http.Request) int {
	n, err := strconv.Atoi(r.URL.Query().Get("limit"))
	if err != nil || n <= 0 {
		return 50
	}
	return min(n, 100)
}

func idempotencyKey(r *http.Request) string {
	k := strings.TrimSpace(r.Header.Get("Idempotency-Key"))
	if len(k) > 128 {
		k = k[:128]
	}
	return k
}

func (h *Handlers) Inbox(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.Inbox(r.Context(), principal(r), q.Get("folder"), q.Get("cursor"), queryLimit(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) InboxUnread(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.InboxUnread(r.Context(), principal(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) InboxRecipients(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.Recipients(r.Context(), principal(r), q.Get("q"), q.Get("cursor"), queryLimit(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) CreateConversation(w http.ResponseWriter, r *http.Request) {
	var in service.ConversationInput
	if !decode(w, r, &in) {
		return
	}
	out, created, err := h.S.CreateConversation(r.Context(), principal(r), idempotencyKey(r), in)
	status := http.StatusOK
	if created {
		status = http.StatusCreated
	}
	h.respond(w, r, status, out, err)
}

func (h *Handlers) Conversation(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.Conversation(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) PatchConversation(w http.ResponseWriter, r *http.Request) {
	var raw map[string]json.RawMessage
	if !decode(w, r, &raw) {
		return
	}
	var in service.ConversationPatch
	for k, v := range raw {
		var err error
		switch k {
		case "title":
			var t string
			if err = json.Unmarshal(v, &t); err == nil {
				in.Title = &t
			}
		case "muted_until":
			in.MutedUntilSet = true
			if string(v) != "null" {
				var t time.Time
				if err = json.Unmarshal(v, &t); err == nil {
					in.MutedUntil = &t
				}
			}
		}
		if err != nil {
			writeError(w, http.StatusUnprocessableEntity, "validation_failed", "Invalid "+k, nil)
			return
		}
	}
	out, err := h.S.PatchConversation(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) ConversationMessages(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	out, err := h.S.ListMessages(r.Context(), principal(r), r.PathValue("id"), q.Get("before"), q.Get("after"), queryLimit(r))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) SendConversationMessage(w http.ResponseWriter, r *http.Request) {
	var in service.MessageInput
	if !decode(w, r, &in) {
		return
	}
	in.ClientKey = idempotencyKey(r)
	out, err := h.S.SendMessage(r.Context(), principal(r), r.PathValue("id"), in)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) DeleteConversationMessage(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeleteMessage(r.Context(), principal(r), r.PathValue("id"), r.PathValue("message_id")))
}

func (h *Handlers) ReactToMessage(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Emoji string `json:"emoji"`
	}
	if r.Method == http.MethodPut && !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.ReactToMessage(r.Context(), principal(r), r.PathValue("id"), r.PathValue("message_id"), in.Emoji))
}

func (h *Handlers) ReadConversation(w http.ResponseWriter, r *http.Request) {
	var in struct {
		MessageID string `json:"message_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	noContent(w, r, h.S.MarkConversationRead(r.Context(), principal(r), r.PathValue("id"), in.MessageID))
}

func (h *Handlers) AcceptConversation(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.AcceptConversation(r.Context(), principal(r), r.PathValue("id"))
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) DeclineConversation(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.DeclineConversation(r.Context(), principal(r), r.PathValue("id")))
}

func (h *Handlers) AddConversationMembers(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Members []string `json:"members"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.AddMembers(r.Context(), principal(r), r.PathValue("id"), in.Members)
	h.respond(w, r, http.StatusOK, out, err)
}

func (h *Handlers) RemoveConversationMember(w http.ResponseWriter, r *http.Request) {
	noContent(w, r, h.S.RemoveMember(r.Context(), principal(r), r.PathValue("id"), r.PathValue("account")))
}

func (h *Handlers) ConversationAttachmentTicket(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Count int `json:"count"`
	}
	if r.ContentLength != 0 && !decode(w, r, &in) {
		return
	}
	out, err := h.S.StartConversationAttachment(r.Context(), principal(r), r.PathValue("id"), in.Count)
	h.respond(w, r, http.StatusCreated, out, err)
}

func (h *Handlers) RealtimeTicket(w http.ResponseWriter, r *http.Request) {
	out, err := h.S.RealtimeTicket(r.Context(), principal(r))
	h.respond(w, r, http.StatusCreated, out, err)
}

// RealtimeLiveAccess serves POST /internal/realtime/live-access for api/realtime.
func (h *Handlers) RealtimeLiveAccess(w http.ResponseWriter, r *http.Request) {
	var in struct {
		LiveID    string `json:"live_id"`
		AccountID string `json:"account_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	ok, err := h.S.RealtimeLiveAccess(r.Context(), in.AccountID, in.LiveID)
	h.respond(w, r, http.StatusOK, map[string]any{"allowed": ok}, err)
}

// RealtimeAudience serves POST /internal/realtime/audience for api/realtime;
// the route is guarded by the internal invokers, never a user token.
func (h *Handlers) RealtimeAudience(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ConversationID string `json:"conversation_id"`
		AccountID      string `json:"account_id"`
	}
	if !decode(w, r, &in) {
		return
	}
	out, err := h.S.RealtimeAudience(r.Context(), in.AccountID, in.ConversationID)
	h.respond(w, r, http.StatusOK, map[string]any{"accounts": out}, err)
}
