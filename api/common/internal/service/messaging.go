package service

import (
	"context"
	"encoding/base64"
	"errors"
	"fmt"
	"net/http"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// Direct and group messages (D70 to D72, D81, D82; flows/trust-safety.md §3
// and §4). Order threads keep their own tables: the Inbox only unions them.

// Pinger sends the realtime pointer for a message to accounts' sockets.
type Pinger interface {
	Ping(ctx context.Context, accounts []string, conversationID, messageID string)
}

// Rechecker tells api/realtime to ask again whether accounts' sockets may stay
// in their live rooms; a Pinger may also be one.
type Rechecker interface {
	Recheck(ctx context.Context, accounts []string)
}

const (
	groupMembersMax          = 32
	messageRunesMax          = 1000
	groupTitleRunesMax       = 60
	messagesPerMinute        = 30
	conversationsPerDay      = 20
	strangerChatsPerHour     = 10
	readdCooldown            = time.Hour
	sameTextToStrangersPerHr = 10
	attachmentsPerMinute     = 30
	socketTicketsPerMinute   = 10
	socketTicketTTL          = 60 * time.Second
	declineMute              = 30 * 24 * time.Hour
	previewRunes             = 90
	recipientBatch           = 100
	recipientScanMax         = 1000
	inboxPeopleShown         = 5
	deletedPreview           = "Message deleted"
	linkRemoved              = "[link removed]"

	conversationStateActive  = "active"
	conversationStateRequest = "requested"
	conversationStateLeft    = "left"
	conversationStateRemoved = "removed"
	conversationKindDirect   = "direct"
	conversationKindGroup    = "group"
	folderPrimary            = "primary"
	folderRequests           = "requests"
)

// errMessagingUnavailable is the one answer to every refusal (blocked either
// way, a minor's rule, a restriction, a removed member): a block is never shown.
func errMessagingUnavailable() *Error {
	return conflict("messaging_unavailable", "You can't message this account")
}

func errRequestPending() *Error {
	return conflict("request_pending", "Wait for a reply before sending another message")
}

func errConversationFull() *Error {
	return conflict("conversation_full", "A group holds at most 32 people")
}

func validID(id string) bool { return uuid.Validate(id) == nil }

// directKey is the unique key of a pair: the two ids sorted and joined.
func directKey(a, b string) string {
	if a > b {
		a, b = b, a
	}
	return a + ":" + b
}

func runeLen(s string) int { return len([]rune(s)) }

func truncate(s string, n int) string {
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return strings.TrimSpace(string(r[:n])) + "…"
}

// related is whether the recipient already counts the sender as known: they
// follow the sender, or the two share an order.
func related(followsSender, sharedOrder bool) bool { return followsSender || sharedOrder }

// directState decides where a first message from sender lands for recipient:
// the Primary folder (active) or the recipient's Requests (requested), or
// nowhere. It is the one place the rules of D71, D72 and D86 meet.
func directState(sender, recipient repository.Peer, recipientFollowsSender, sharedOrder bool, now time.Time) (string, error) {
	if recipient.Unavailable || sender.Unavailable {
		return "", errMessagingUnavailable()
	}
	if sender.Restricted(now) && !recipientFollowsSender {
		return "", errMessagingUnavailable()
	}
	if related(recipientFollowsSender, sharedOrder) {
		return conversationStateActive, nil
	}
	if recipient.Minor() && !sender.Minor() {
		return "", errMessagingUnavailable()
	}
	return conversationStateRequest, nil
}

// groupState decides how an account added to a group by `adder` joins: a
// minor takes no group from someone they do not follow (D72); anyone else who
// does not follow the adder sees the group in Requests first.
func groupState(adder, member repository.Peer, memberFollowsAdder, sharedOrder bool, now time.Time) (string, error) {
	if member.Unavailable {
		return "", errMessagingUnavailable()
	}
	if adder.Restricted(now) && !memberFollowsAdder {
		return "", errMessagingUnavailable()
	}
	if related(memberFollowsAdder, sharedOrder) {
		return conversationStateActive, nil
	}
	if member.Minor() {
		return "", errMessagingUnavailable()
	}
	return conversationStateRequest, nil
}

func (s *Services) now() time.Time {
	if s.Now != nil {
		return s.Now()
	}
	return time.Now()
}

// ── Reading one conversation ────────────────────────────────────────────

// loadConversation finds a conversation the caller belongs to. A direct
// conversation with an account the caller blocked is gone for the caller.
func (s *Services) loadConversation(ctx context.Context, tx pgx.Tx, p *Principal, id string) (*repository.ConvRow, error) {
	if !validID(id) {
		return nil, repository.ErrNotFound
	}
	c, err := repository.ConversationOf(ctx, tx, id, p.AccountID)
	if err != nil {
		return nil, err
	}
	if c.Kind == conversationKindDirect {
		members, err := repository.MembersOf(ctx, tx, c.ID)
		if err != nil {
			return nil, err
		}
		for _, m := range members {
			if m.AccountID == p.AccountID {
				continue
			}
			if blocked, err := repository.IBlocked(ctx, tx, p.AccountID, m.AccountID); err != nil || blocked {
				if err != nil {
					return nil, err
				}
				return nil, repository.ErrNotFound
			}
		}
	}
	return c, nil
}

// locked is true when the composer is replaced: the caller left or was
// removed, or the other side of a direct chat blocked them or is gone.
func (s *Services) locked(ctx context.Context, tx pgx.Tx, p *Principal, c *repository.ConvRow, members []repository.MemberRow, peers map[string]repository.Peer) (bool, error) {
	if c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved {
		return true, nil
	}
	if c.Kind != conversationKindDirect {
		return false, nil
	}
	other := ""
	for _, m := range members {
		if m.AccountID != p.AccountID {
			other = m.AccountID
		}
	}
	peer, ok := peers[other]
	if other == "" || !ok || peer.Unavailable {
		return true, nil
	}
	blocked, err := repository.BlockedAmong(ctx, tx, p.AccountID, []string{other})
	return blocked[other], err
}

func (s *Services) conversationView(ctx context.Context, tx pgx.Tx, p *Principal, c *repository.ConvRow) (*model.Conversation, error) {
	if c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved {
		// A member who left sees a locked shell: no current name, no member list.
		out := &model.Conversation{ID: c.ID, Kind: c.Kind, Members: []model.ConversationMember{}, Locked: true, CreatedAt: c.CreatedAt}
		peers, err := repository.PeersByID(ctx, tx, []string{p.AccountID})
		if err != nil {
			return nil, err
		}
		if me, ok := peers[p.AccountID]; ok {
			out.Members = append(out.Members, model.ConversationMember{Account: me.AccountRef, Role: c.MyRole, State: c.MyState})
		}
		return out, nil
	}
	members, err := repository.MembersOf(ctx, tx, c.ID)
	if err != nil {
		return nil, err
	}
	ids := make([]string, len(members))
	for i, m := range members {
		ids[i] = m.AccountID
	}
	peers, err := repository.PeersByID(ctx, tx, ids)
	if err != nil {
		return nil, err
	}
	locked, err := s.locked(ctx, tx, p, c, members, peers)
	if err != nil {
		return nil, err
	}
	title := c.Title
	if title != nil && c.MyState == conversationStateRequest {
		t := stripLinks(*title) // no link is live in Requests until the request is accepted (D71)
		title = &t
	}
	out := &model.Conversation{ID: c.ID, Kind: c.Kind, Title: title, Members: []model.ConversationMember{}, Locked: locked, CreatedAt: c.CreatedAt}
	if c.MyMutedUntil != nil && c.MyMutedUntil.After(s.now()) {
		out.MutedUntil = c.MyMutedUntil
	}
	hide := c.MyState == conversationStateRequest // no link is live in Requests
	for _, m := range members {
		peer, ok := peers[m.AccountID]
		if !ok {
			continue
		}
		state := m.State
		switch {
		case m.AccountID == p.AccountID, m.State == conversationStateActive, m.State == conversationStateRequest:
		case declinedFor(m, p.AccountID):
			state = conversationStateRequest // to the one who asked, a decline reads as a request still waiting
		default:
			continue
		}
		ref := peer.AccountRef
		if hide && m.AccountID != p.AccountID {
			ref = plainRef(ref)
		}
		out.Members = append(out.Members, model.ConversationMember{Account: ref, Role: m.Role, State: state})
	}
	if c.MyState == conversationStateRequest {
		from := ""
		if c.Kind == conversationKindDirect {
			for _, m := range members {
				if m.AccountID != p.AccountID {
					from = m.AccountID
				}
			}
		} else {
			from = requesterOf(c, members, p.AccountID)
		}
		if peer, ok := peers[from]; ok {
			out.Request = &model.ConversationRequest{From: plainRef(peer.AccountRef), State: "pending"}
		}
	}
	return out, nil
}

// declinedFor is a member who declined a request that `viewer` made: the row
// the viewer reads as a request still waiting.
func declinedFor(m repository.MemberRow, viewer string) bool {
	return m.State == conversationStateLeft && m.DeclinedAt != nil && m.AddedBy != nil && *m.AddedBy == viewer
}

// plainRef is an account as a Requests folder shows it: a name and a username
// are text the sender chose, so no link in either is live until the request is accepted.
func plainRef(ref model.AccountRef) model.AccountRef {
	ref.DisplayName = stripLinks(ref.DisplayName)
	ref.Username = stripLinks(ref.Username)
	return ref
}

// Conversation is GET /conversations/{id}.
func (s *Services) Conversation(ctx context.Context, p *Principal, id string) (*model.Conversation, error) {
	var out *model.Conversation
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, id)
		if err != nil {
			return err
		}
		out, err = s.conversationView(ctx, tx, p, c)
		return err
	})
	return out, err
}

// ConversationPatch is PATCH /conversations/{id}: a group's title (its owner)
// and the caller's own mute.
type ConversationPatch struct {
	Title         *string
	MutedUntil    *time.Time
	MutedUntilSet bool
}

func (s *Services) PatchConversation(ctx context.Context, p *Principal, id string, in ConversationPatch) (*model.Conversation, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	var title string
	if in.Title != nil {
		title = strings.TrimSpace(*in.Title)
		if title == "" || runeLen(title) > groupTitleRunesMax {
			return nil, invalid("A group name is 1 to 60 characters")
		}
	}
	var out *model.Conversation
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved {
			return errMessagingUnavailable()
		}
		var systemLine string
		if in.Title != nil {
			if c.Kind != conversationKindGroup {
				return invalid("Only a group has a name")
			}
			if c.MyRole != "owner" {
				return newErr(http.StatusForbidden, "forbidden", "Only the group owner can rename it")
			}
			if c.Title == nil || *c.Title != title {
				if err := repository.SetConversationTitle(ctx, tx, c.ID, title); err != nil {
					return err
				}
				c.Title = &title
				systemLine = fmt.Sprintf("%s renamed the group to %s", s.nameOf(ctx, tx, p.AccountID), title)
			}
		}
		if in.MutedUntilSet {
			if err := repository.SetMemberMute(ctx, tx, c.ID, p.AccountID, in.MutedUntil); err != nil {
				return err
			}
			c.MyMutedUntil = in.MutedUntil
		}
		if systemLine != "" {
			if _, err := s.systemLine(ctx, tx, c.ID, systemLine); err != nil {
				return err
			}
		}
		out, err = s.conversationView(ctx, tx, p, c)
		return err
	})
	return out, err
}

// putMember writes a member row. Another account put straight into Active (a
// follower or an order partner, checked by the caller), or put back after it
// left or was removed (the cooldown, the mute and the request rules checked by
// the caller), is written with row-level security lifted: the database lets an
// owner write only a first request for someone else.
func (s *Services) putMember(ctx context.Context, tx pgx.Tx, conv, account, role, state, addedBy string, again bool) error {
	if account != addedBy && (state == conversationStateActive || again) {
		return repository.Bypass(ctx, tx, func() error {
			return repository.PutMember(ctx, tx, conv, account, role, state, addedBy)
		})
	}
	return repository.PutMember(ctx, tx, conv, account, role, state, addedBy)
}

// lockRequests holds the sender's request-creating writes one at a time until
// the transaction ends, so the checks that precede each write (one request per
// stranger, the day's and the hour's caps) are read after the last one landed.
func (s *Services) lockRequests(ctx context.Context, tx pgx.Tx, sender string, strangers ...string) error {
	return repository.LockRequests(ctx, tx, sender, strangers...)
}

// setMemberState moves a member row where the database lets no member move it
// alone (coming back after a decline, a decline lifted): the caller has checked
// blocks, mutes and the request rules, so the write runs with row-level
// security lifted for the one statement.
func (s *Services) setMemberState(ctx context.Context, tx pgx.Tx, conv, account, state string) error {
	return repository.Bypass(ctx, tx, func() error { return repository.SetMemberState(ctx, tx, conv, account, state) })
}

func (s *Services) nameOf(ctx context.Context, tx pgx.Tx, account string) string {
	peers, err := repository.PeersByID(ctx, tx, []string{account})
	if err != nil || len(peers) == 0 {
		return "Someone"
	}
	return peers[account].DisplayName
}

// systemLine stores a line like "Kiki added Tolu" (a null sender) and makes it the last message.
func (s *Services) systemLine(ctx context.Context, tx pgx.Tx, conv, text string) (row *repository.ChatMessageRow, err error) {
	err = repository.Bypass(ctx, tx, func() (err error) {
		row, err = repository.AddMessage(ctx, tx, repository.NewMessage{ConversationID: conv, Kind: "system", Body: &text})
		return err
	})
	return row, err
}

// muteOf reads the mute `account` put on `muted` with row-level security
// lifted: the muted sender is not the mute's owner and must not learn of it.
func (s *Services) muteOf(ctx context.Context, tx pgx.Tx, account, muted string) (created, until time.Time, found bool, err error) {
	err = repository.Bypass(ctx, tx, func() (err error) {
		created, until, found, err = repository.MuteOf(ctx, tx, account, muted)
		return err
	})
	return created, until, found, err
}

func (s *Services) dropMute(ctx context.Context, tx pgx.Tx, account, muted string) error {
	return repository.Bypass(ctx, tx, func() error { return repository.DropMute(ctx, tx, account, muted) })
}

// ── Accept and decline ──────────────────────────────────────────────────

// AcceptConversation moves a request to Primary.
func (s *Services) AcceptConversation(ctx context.Context, p *Principal, id string) (*model.Conversation, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	var out *model.Conversation
	var pingTo []string
	var lastMessage string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if c.MyState != conversationStateRequest {
			return repository.ErrNotFound
		}
		if moved, err := repository.MoveMember(ctx, tx, c.ID, p.AccountID, []string{conversationStateRequest}, conversationStateActive); err != nil {
			return err
		} else if !moved {
			return repository.ErrNotFound // answered by another call first
		}
		if err := repository.ReadConversationNotifications(ctx, tx, p.AccountID, c.ID); err != nil {
			return err
		}
		c.MyState = conversationStateActive
		if c.LastMessageID != nil {
			lastMessage = *c.LastMessageID
		}
		pingTo, err = s.otherMembers(ctx, tx, c.ID, p.AccountID)
		if err != nil {
			return err
		}
		out, err = s.conversationView(ctx, tx, p, c)
		return err
	})
	if err == nil {
		s.ping(ctx, pingTo, id, lastMessage)
	}
	return out, err
}

// DeclineConversation hides a request and mutes its sender for 30 days (D71).
func (s *Services) DeclineConversation(ctx context.Context, p *Principal, id string) error {
	if err := active(p); err != nil {
		return err
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if c.MyState != conversationStateRequest {
			return repository.ErrNotFound
		}
		sender := ""
		if c.Kind == conversationKindDirect {
			members, err := repository.MembersOf(ctx, tx, c.ID)
			if err != nil {
				return err
			}
			for _, m := range members {
				if m.AccountID != p.AccountID {
					sender = m.AccountID
				}
			}
		} else {
			sender = s.requester(ctx, tx, c, p.AccountID)
		}
		if moved, err := repository.DeclineMember(ctx, tx, c.ID, p.AccountID); err != nil {
			return err
		} else if !moved {
			return repository.ErrNotFound // answered by another call first
		}
		if err := repository.ReadConversationNotifications(ctx, tx, p.AccountID, c.ID); err != nil {
			return err
		}
		if sender == "" {
			return nil
		}
		return repository.PutMute(ctx, tx, p.AccountID, sender, s.now().Add(declineMute))
	})
}

// requesterOf is the account that put `me` into a group's Requests: the one
// that added them, or the creator of a group made before members were tracked.
func requesterOf(c *repository.ConvRow, members []repository.MemberRow, me string) string {
	for _, m := range members {
		if m.AccountID == me && m.AddedBy != nil {
			return *m.AddedBy
		}
	}
	return deref(c.CreatedBy)
}

func (s *Services) requester(ctx context.Context, tx pgx.Tx, c *repository.ConvRow, me string) string {
	members, err := repository.MembersOf(ctx, tx, c.ID)
	if err != nil {
		return deref(c.CreatedBy)
	}
	return requesterOf(c, members, me)
}

func (s *Services) otherMembers(ctx context.Context, tx pgx.Tx, conv, me string) ([]string, error) {
	members, err := repository.MembersOf(ctx, tx, conv)
	if err != nil {
		return nil, err
	}
	var out []string
	for _, m := range members {
		if m.AccountID != me && (m.State == conversationStateActive || m.State == conversationStateRequest) {
			out = append(out, m.AccountID)
		}
	}
	return out, nil
}

func (s *Services) ping(ctx context.Context, accounts []string, conv, message string) {
	if s.Pings != nil && len(accounts) > 0 {
		s.Pings.Ping(ctx, accounts, conv, message)
	}
}

// ── The Inbox ───────────────────────────────────────────────────────────

func encodeInboxCursor(e repository.InboxEntry) string {
	return base64.RawURLEncoding.EncodeToString([]byte(strconv.FormatInt(e.At.UnixMicro(), 10) + "|" + e.ID))
}

func decodeInboxCursor(c string) (*time.Time, string, bool) {
	if c == "" {
		return nil, "", true
	}
	raw, err := base64.RawURLEncoding.DecodeString(c)
	if err != nil {
		return nil, "", false
	}
	micro, id, ok := strings.Cut(string(raw), "|")
	n, err := strconv.ParseInt(micro, 10, 64)
	if !ok || err != nil || id == "" {
		return nil, "", false
	}
	t := time.UnixMicro(n).UTC()
	return &t, id, true
}

var statusLabels = map[string]string{
	"requested": "Requested", "quoted": "Quote sent", "paid": "Paid", "in_progress": "In progress", "shipped": "Shipped",
	"delivered": "Delivered", "refunded": "Refunded", "declined": "Declined", "disputed": "In dispute", "cancelled": "Cancelled",
}

// preview is the one line an Inbox row shows for a message.
func preview(kind string, body *string, reaction *string, deleted bool, mine bool, hideLinks bool) string {
	if deleted {
		return deletedPreview
	}
	var text string
	switch kind {
	case "image":
		text = "Photo"
	case "shared_post":
		text = "Shared a look"
	case "shared_reel":
		text = "Shared a Reel"
	case "shared_story":
		text = "Shared a story"
	case "story_reply":
		switch {
		case body != nil && *body != "":
			text = *body
		case mine:
			text = "Reacted to their story"
		default:
			text = "Reacted to your story"
		}
	default:
		if body != nil {
			text = *body
		}
	}
	if hideLinks {
		text = stripLinks(text)
	}
	return truncate(strings.Join(strings.Fields(text), " "), previewRunes)
}

func (s *Services) Inbox(ctx context.Context, p *Principal, folder, cursor string, limit int) (model.Page[model.InboxItem], error) {
	out := model.Page[model.InboxItem]{Items: []model.InboxItem{}}
	if folder == "" {
		folder = folderPrimary
	}
	if folder != folderPrimary && folder != folderRequests {
		return out, invalid("folder is primary or requests")
	}
	at, afterID, ok := decodeInboxCursor(cursor)
	if !ok {
		return out, invalid("That cursor is not valid")
	}
	limit = ClampN(limit)
	var thumbs = map[string]string{}
	// One connection, two round trips: the page of entries, then every row's parts keyed by its id (N250).
	err := s.DB.AccountPipeline(ctx, p.AccountID, func(pl *repository.Pipeline) error {
		var entries []repository.InboxEntry
		if err := pl.Send(ctx, func(b *pgx.Batch) {
			repository.QueueInboxEntries(b, &entries, p.AccountID, folder, at, afterID, limit+1)
		}); err != nil {
			return err
		}
		if len(entries) > limit {
			entries = entries[:limit]
			next := encodeInboxCursor(entries[limit-1])
			out.NextCursor = &next
		}
		var convIDs, orderIDs []string
		for _, e := range entries {
			if e.Kind == "order" {
				orderIDs = append(orderIDs, e.ID)
			} else {
				convIDs = append(convIDs, e.ID)
			}
		}
		var convRows []repository.InboxConv
		var orderRows []repository.InboxOrder
		var others map[string][]repository.Peer
		var peers map[string]repository.Peer
		if len(entries) > 0 {
			if err := pl.Send(ctx, func(b *pgx.Batch) {
				repository.QueueInboxRows(b, p.AccountID, convIDs, orderIDs, &convRows, &others, &orderRows, &peers)
			}); err != nil {
				return err
			}
		}
		convs := map[string]repository.InboxConv{}
		for _, c := range convRows {
			convs[c.ID] = c
		}
		orders := map[string]repository.InboxOrder{}
		for _, o := range orderRows {
			orders[o.RequestID] = o
		}
		now := s.now()
		for _, e := range entries {
			if e.Kind == "order" {
				o, ok := orders[e.ID]
				if !ok {
					continue
				}
				out.Items = append(out.Items, s.orderRow(p, o, peers[o.OtherID], thumbs))
				continue
			}
			c, ok := convs[e.ID]
			if !ok {
				continue
			}
			out.Items = append(out.Items, s.conversationRow(p, c, others[e.ID], folder == folderRequests, now))
		}
		return nil
	})
	for i := range out.Items {
		if card := out.Items[i].Order; card != nil {
			if key := thumbs[card.RequestID]; key != "" {
				card.ThumbURL = s.thumb(ctx, &key)
			}
		}
	}
	return out, err
}

func (s *Services) orderRow(p *Principal, o repository.InboxOrder, other repository.Peer, thumbs map[string]string) model.InboxItem {
	label := statusLabels[o.Status]
	card := &model.OrderCard{RequestID: o.RequestID, OrderNumber: o.OrderNumber, Status: o.Status, StatusLabel: label}
	if amount := o.QuoteMinor; amount != nil {
		card.Price = &model.Price{AmountMinor: *amount, Currency: o.Currency}
	} else if o.BudgetMinor != nil {
		card.Price = &model.Price{AmountMinor: *o.BudgetMinor, Currency: o.Currency}
	}
	if o.ThumbKey != "" {
		thumbs[o.RequestID] = o.ThumbKey
	}
	last := &model.LastMessage{Preview: label, At: o.At, Kind: "system"}
	if o.LastBody != nil && o.LastAt != nil {
		last = &model.LastMessage{Preview: preview("text", o.LastBody, nil, false, false, false), At: *o.LastAt, SenderID: o.LastAuthor, Kind: "text"}
	}
	title := other.DisplayName
	if title == "" {
		title = "Order " + o.OrderNumber
	}
	return model.InboxItem{Kind: "order", ID: o.RequestID, Title: title, AvatarURL: other.AvatarURL, Participants: refsOf([]repository.Peer{other}, false),
		LastMessage: last, Unread: o.Unread, Order: card}
}

func refsOf(peers []repository.Peer, hideLinks bool) []model.AccountRef {
	out := make([]model.AccountRef, 0, len(peers))
	for _, p := range peers {
		if p.ID != "" {
			ref := p.AccountRef
			if hideLinks {
				ref = plainRef(ref)
			}
			out = append(out, ref)
		}
	}
	return out
}

func (s *Services) conversationRow(p *Principal, c repository.InboxConv, others []repository.Peer, requests bool, now time.Time) model.InboxItem {
	item := model.InboxItem{Kind: c.Kind, ID: c.ID, Unread: c.Unread, Participants: refsOf(others, requests),
		Muted: c.MutedUntil != nil && c.MutedUntil.After(now)}
	if len(item.Participants) > inboxPeopleShown {
		item.Participants = item.Participants[:inboxPeopleShown]
	}
	switch {
	case c.Kind == conversationKindDirect && len(others) > 0:
		item.Title, item.AvatarURL = others[0].DisplayName, others[0].AvatarURL
		if requests {
			item.Title = stripLinks(item.Title) // a name is text the sender chose: no link is live in Requests
		}
	case c.Kind == conversationKindDirect:
		item.Title = "Deleted account"
	case c.Title != nil && *c.Title != "":
		item.Title = *c.Title
		if requests {
			item.Title = stripLinks(item.Title)
		}
	default:
		item.Title = groupName(others)
		if requests {
			item.Title = stripLinks(item.Title)
		}
	}
	if c.LastID != nil && c.LastAt != nil {
		item.LastMessage = &model.LastMessage{
			Preview: preview(deref(c.LastKind), c.LastBody, c.LastReaction, c.LastDeleted, c.LastSender != nil && *c.LastSender == p.AccountID, requests),
			At:      *c.LastAt, SenderID: c.LastSender, Kind: deref(c.LastKind),
		}
	}
	return item
}

// groupName names an untitled group by its members: "Chidi, Nneka and 2 others".
func groupName(others []repository.Peer) string {
	if len(others) == 0 {
		return "Group"
	}
	names := make([]string, 0, 2)
	for _, o := range others[:min(2, len(others))] {
		names = append(names, strings.Fields(o.DisplayName + " ")[0])
	}
	switch rest := len(others) - len(names); {
	case rest == 0 && len(names) == 2:
		return names[0] + " and " + names[1]
	case rest == 0:
		return names[0]
	case rest == 1:
		return names[0] + ", " + names[1] + " and 1 other"
	default:
		return fmt.Sprintf("%s, %s and %d others", names[0], names[1], rest)
	}
}

// InboxUnread is GET /inbox/unread: how many rows hold something unread.
func (s *Services) InboxUnread(ctx context.Context, p *Principal) (model.UnreadCounts, error) {
	var out model.UnreadCounts
	err := s.as(ctx, p, func(tx pgx.Tx) (err error) {
		out.Primary, out.Requests, err = repository.UnreadFolders(ctx, tx, p.AccountID)
		return err
	})
	return out, err
}

// ── New Message and New Group ───────────────────────────────────────────

// Recipients lists people the caller may start a conversation with: those
// they follow, or a name search. An account the rules refuse is never listed,
// and only an account that answered 13 to 17 finds a minor by name (D72).
func (s *Services) Recipients(ctx context.Context, p *Principal, q string, cursor string, limit int) (model.Page[model.Recipient], error) {
	out := model.Page[model.Recipient]{Items: []model.Recipient{}}
	q = strings.TrimSpace(q)
	limit = ClampN(limit)
	offset := DecodeOffset(cursor)
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		me, err := s.peer(ctx, tx, p.AccountID)
		if err != nil {
			return err
		}
		raw, scanned := offset, 0
		for len(out.Items) <= limit && scanned < recipientScanMax {
			batch, err := repository.RecipientRows(ctx, tx, p.AccountID, q, raw, recipientBatch)
			if err != nil {
				return err
			}
			if len(batch) == 0 {
				break
			}
			ids := make([]string, len(batch))
			for i, b := range batch {
				ids[i] = b.ID
			}
			followsMe, err := repository.FollowersAmong(ctx, tx, ids, p.AccountID)
			if err != nil {
				return err
			}
			iFollow, err := repository.FollowedAmong(ctx, tx, p.AccountID, ids)
			if err != nil {
				return err
			}
			shared, err := repository.OrderPartners(ctx, tx, p.AccountID, ids)
			if err != nil {
				return err
			}
			for _, b := range batch {
				raw++
				scanned++
				if q != "" && !me.Teen() && b.Minor() {
					continue
				}
				if _, err := directState(me, b, followsMe[b.ID], shared[b.ID], s.now()); err != nil {
					continue
				}
				out.Items = append(out.Items, model.Recipient{Account: b.AccountRef, FollowsYou: followsMe[b.ID], YouFollow: iFollow[b.ID]})
				if len(out.Items) > limit {
					break
				}
			}
			if len(batch) < recipientBatch {
				break
			}
		}
		if len(out.Items) > limit {
			out.Items = out.Items[:limit]
			next := encodeOffset(raw - 1)
			out.NextCursor = &next
		}
		return nil
	})
	return out, err
}

func (s *Services) peer(ctx context.Context, tx pgx.Tx, id string) (repository.Peer, error) {
	peers, err := repository.PeersByID(ctx, tx, []string{id})
	if err != nil {
		return repository.Peer{}, err
	}
	peer, ok := peers[id]
	if !ok {
		return repository.Peer{}, repository.ErrNotFound
	}
	return peer, nil
}

// ── Starting conversations ──────────────────────────────────────────────

// ConversationInput is POST /conversations.
type ConversationInput struct {
	Members []string      `json:"members"`
	Title   string        `json:"title"`
	Message *MessageInput `json:"message"`
}

// CreateConversation opens a direct conversation (the existing one for the
// pair comes back with created false) or a group of 3 to 32 with the caller.
// An optional first message goes in the same transaction; any refusal undoes
// the whole thing.
func (s *Services) CreateConversation(ctx context.Context, p *Principal, key string, in ConversationInput) (*model.Conversation, bool, error) {
	if err := active(p); err != nil {
		return nil, false, err
	}
	ctx, fan := withFanout(ctx)
	defer s.flushFanout(ctx, p, fan)
	members := make([]string, 0, len(in.Members))
	seen := map[string]bool{p.AccountID: true}
	for _, m := range in.Members {
		m = strings.ToLower(strings.TrimSpace(m))
		if !validID(m) {
			return nil, false, invalid("members must be account ids")
		}
		if !seen[m] {
			seen[m] = true
			members = append(members, m)
		}
	}
	if len(members) == 0 {
		return nil, false, invalid("Add at least one person")
	}
	if len(members)+1 > groupMembersMax {
		return nil, false, errConversationFull()
	}
	title := strings.TrimSpace(in.Title)
	if runeLen(title) > groupTitleRunesMax {
		return nil, false, invalid("A group name is at most 60 characters")
	}
	if in.Message != nil {
		in.Message.ClientKey = key
		if in.Message.Kind == "image" {
			return nil, false, invalid("Send the picture once the conversation is open")
		}
	}
	if len(members) == 1 {
		var out *model.Conversation
		var created bool
		var ping pingList
		var err error
		message := in.Message
		for attempt := 0; attempt < 3; attempt++ { // a concurrent first message for the pair loses on the unique key and finds it
			ping = pingList{}
			err = s.as(ctx, p, func(tx pgx.Tx) error {
				c, made, err := s.openDirect(ctx, tx, p, members[0])
				if err != nil {
					return err
				}
				created = made
				if message != nil {
					if _, err := s.sendTx(ctx, tx, p, c, *message, &ping, nil); err != nil {
						return err
					}
					c, err = repository.ConversationOf(ctx, tx, c.ID, p.AccountID)
					if err != nil {
						return err
					}
				}
				out, err = s.conversationView(ctx, tx, p, c)
				return err
			})
			// A look card attached by Message Designer is not sent again to a request still waiting: the chat opens as it is.
			var apiErr *Error
			if message != nil && message.Kind == "shared_post" && !created && errors.As(err, &apiErr) && apiErr.Code == "request_pending" {
				message = nil
				continue
			}
			if !errors.Is(err, repository.ErrConflict) {
				break
			}
		}
		if err == nil {
			ping.send(ctx, s)
		}
		return out, created, err
	}
	run := func() (*model.Conversation, error) {
		var out *model.Conversation
		var ping pingList
		err := s.as(ctx, p, func(tx pgx.Tx) error {
			var err error
			out, err = s.openGroup(ctx, tx, p, members, title, in.Message, &ping)
			return err
		})
		if err == nil {
			ping.send(ctx, s)
		}
		return out, err
	}
	out, err := Idempotent(ctx, s, p, "conversation", key, in, run)
	return out, true, err
}

// openDirect finds or creates the direct conversation between the caller and
// another account, applying every rule for a first message (D71, D72, D81).
func (s *Services) openDirect(ctx context.Context, tx pgx.Tx, p *Principal, otherID string) (*repository.ConvRow, bool, error) {
	if err := s.lockRequests(ctx, tx, p.AccountID, otherID); err != nil {
		return nil, false, err
	}
	peers, err := repository.PeersByID(ctx, tx, []string{p.AccountID, otherID})
	if err != nil {
		return nil, false, err
	}
	me, ok1 := peers[p.AccountID]
	other, ok2 := peers[otherID]
	if !ok1 || !ok2 || other.Unavailable {
		return nil, false, errMessagingUnavailable()
	}
	blocked, err := repository.BlockedAmong(ctx, tx, p.AccountID, []string{otherID})
	if err != nil {
		return nil, false, err
	}
	if blocked[otherID] {
		return nil, false, errMessagingUnavailable()
	}
	key := directKey(p.AccountID, otherID)
	c, err := repository.DirectOf(ctx, tx, key, p.AccountID)
	switch {
	case err == nil:
		if c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved {
			if err := s.setMemberState(ctx, tx, c.ID, p.AccountID, conversationStateActive); err != nil {
				return nil, false, err
			}
			if err := s.dropMute(ctx, tx, p.AccountID, otherID); err != nil {
				return nil, false, err
			}
			c.MyState = conversationStateActive
		}
		return c, false, nil
	case !errors.Is(err, repository.ErrNotFound):
		return nil, false, err
	}
	followsMe, err := repository.FollowersAmong(ctx, tx, []string{otherID}, p.AccountID)
	if err != nil {
		return nil, false, err
	}
	shared, err := repository.OrderPartners(ctx, tx, p.AccountID, []string{otherID})
	if err != nil {
		return nil, false, err
	}
	state, err := s.admitRequest(ctx, tx, me, other, followsMe[otherID], shared[otherID])
	if err != nil {
		return nil, false, err
	}
	id, err := repository.NewConversation(ctx, tx, conversationKindDirect, nil, p.AccountID, &key)
	if err != nil {
		return nil, false, err
	}
	if err := s.putMember(ctx, tx, id, p.AccountID, "member", conversationStateActive, p.AccountID, false); err != nil {
		return nil, false, err
	}
	if err := s.putMember(ctx, tx, id, otherID, "member", state, p.AccountID, false); err != nil {
		return nil, false, err
	}
	c, err = repository.ConversationOf(ctx, tx, id, p.AccountID)
	return c, true, err
}

// startLimits is the cap on new conversations: 20 a day (api.md §3). The hourly
// cap on strangers is strangerLimit.
func (s *Services) startLimits(ctx context.Context, tx pgx.Tx, me string) error {
	day, err := repository.ConversationsStartedSince(ctx, tx, me, 24*time.Hour, false)
	if err != nil {
		return err
	}
	if day >= conversationsPerDay {
		return rateLimited(time.Hour, "You've started the most conversations for today")
	}
	return nil
}

// requestGate is what a sender is answered before any cap is read, so a request
// that was declined answers exactly as one still waiting does, under every
// limit: a live mute from the account (on the sender, or on whoever first put
// them in this conversation) or a request of the sender's that the account has
// not answered is request_pending; a pause after the sender had them removed, or
// they left, is the cooldown. Someone the sender is known to (a follower, an
// order partner) is not put into Requests, so only the mute applies.
func (s *Services) requestGate(ctx context.Context, tx pgx.Tx, from, to string, known bool, prior *repository.MemberRow) error {
	adders := []string{from}
	if !known && prior != nil && prior.AddedBy != nil && *prior.AddedBy != from {
		adders = append(adders, *prior.AddedBy)
	}
	for _, adder := range adders {
		if _, until, found, err := s.muteOf(ctx, tx, to, adder); err != nil {
			return err
		} else if found && until.After(s.now()) {
			return errRequestPending() // a mute never shows: it answers as a request still waiting does
		}
	}
	if known {
		return nil
	}
	if open, err := s.requestOpen(ctx, tx, from, to); err != nil {
		return err
	} else if open {
		return errRequestPending()
	}
	if gone, err := s.recentlyRemoved(ctx, tx, from, to); err != nil {
		return err
	} else if gone {
		return rateLimited(readdCooldown, "Too soon to add them again; try again later")
	}
	if prior != nil && prior.LeftAt != nil && s.now().Sub(*prior.LeftAt) < readdCooldown {
		return rateLimited(readdCooldown, "Too soon to add them again; try again later")
	}
	return nil
}

// admitRequest decides a new request from one account to another, for a direct
// message, a story reply and a declined chat brought back alike, and reads its
// checks in the one order: the gate that must look like a request waiting, the
// age and restriction rules, then the day's cap and the hour's cap on strangers.
func (s *Services) admitRequest(ctx context.Context, tx pgx.Tx, from, to repository.Peer, follows, shared bool) (string, error) {
	if err := s.requestGate(ctx, tx, from.ID, to.ID, related(follows, shared), nil); err != nil {
		return "", err
	}
	state, err := directState(from, to, follows, shared, s.now())
	if err != nil {
		return "", err
	}
	if err := s.startLimits(ctx, tx, from.ID); err != nil {
		return "", err
	}
	if !follows {
		if err := s.strangerLimit(ctx, tx, from.ID, []string{to.ID}); err != nil {
			return "", err
		}
	}
	return state, nil
}

// reopenDeclined brings a chat the recipient declined or hid back once their
// mute has lapsed, under the rules of a first message: it lands in Primary for a
// follower or an order partner, in Requests otherwise.
func (s *Services) reopenDeclined(ctx context.Context, tx pgx.Tx, from, to repository.Peer, follows bool, conv string) (string, error) {
	shared, err := repository.OrderPartners(ctx, tx, from.ID, []string{to.ID})
	if err != nil {
		return "", err
	}
	state, err := s.admitRequest(ctx, tx, from, to, follows, shared[to.ID])
	if err != nil {
		return "", err
	}
	if err := s.setMemberState(ctx, tx, conv, to.ID, state); err != nil {
		return "", err
	}
	return state, s.dropMute(ctx, tx, to.ID, from.ID)
}

// recentlyRemoved reports that `from` had `account` removed, or `account` left,
// within the re-add cooldown, read with row-level security lifted.
func (s *Services) recentlyRemoved(ctx context.Context, tx pgx.Tx, from, account string) (gone bool, err error) {
	err = repository.Bypass(ctx, tx, func() (err error) {
		gone, err = repository.RemovedWithin(ctx, tx, from, account, readdCooldown)
		return err
	})
	return gone, err
}

func (s *Services) openGroup(ctx context.Context, tx pgx.Tx, p *Principal, members []string, title string, first *MessageInput, ping *pingList) (*model.Conversation, error) {
	if err := s.lockRequests(ctx, tx, p.AccountID, members...); err != nil {
		return nil, err
	}
	all := append([]string{p.AccountID}, members...)
	peers, err := repository.PeersByID(ctx, tx, all)
	if err != nil {
		return nil, err
	}
	states, err := s.memberStates(ctx, tx, p, peers, members, nil)
	if err != nil {
		return nil, err
	}
	if err := s.startLimits(ctx, tx, p.AccountID); err != nil {
		return nil, err
	}
	var t *string
	if title != "" {
		t = &title
	}
	id, err := repository.NewConversation(ctx, tx, conversationKindGroup, t, p.AccountID, nil)
	if err != nil {
		return nil, err
	}
	if err := s.putMember(ctx, tx, id, p.AccountID, "owner", conversationStateActive, p.AccountID, false); err != nil {
		return nil, err
	}
	names := make([]string, 0, len(members))
	for _, m := range members {
		if err := s.putMember(ctx, tx, id, m, "member", states[m], p.AccountID, false); err != nil {
			return nil, err
		}
		names = append(names, peers[m].DisplayName)
	}
	line, err := s.systemLine(ctx, tx, id, fmt.Sprintf("%s created the group", peers[p.AccountID].DisplayName))
	if err != nil {
		return nil, err
	}
	ping.add(id, line.ID, members...)
	c, err := repository.ConversationOf(ctx, tx, id, p.AccountID)
	if err != nil {
		return nil, err
	}
	if first != nil {
		if _, err := s.sendTx(ctx, tx, p, c, *first, ping, nil); err != nil {
			return nil, err
		}
		if c, err = repository.ConversationOf(ctx, tx, id, p.AccountID); err != nil {
			return nil, err
		}
	}
	return s.conversationView(ctx, tx, p, c)
}

// memberStates checks everyone being added to a group and says how each joins.
// prior holds the rows of those who were in the group before and left or were removed.
func (s *Services) memberStates(ctx context.Context, tx pgx.Tx, p *Principal, peers map[string]repository.Peer, members []string, prior map[string]repository.MemberRow) (map[string]string, error) {
	me, ok := peers[p.AccountID]
	if !ok {
		return nil, errMessagingUnavailable()
	}
	blocked, err := repository.BlockedAmong(ctx, tx, p.AccountID, members)
	if err != nil {
		return nil, err
	}
	followsMe, err := repository.FollowersAmong(ctx, tx, members, p.AccountID)
	if err != nil {
		return nil, err
	}
	shared, err := repository.OrderPartners(ctx, tx, p.AccountID, members)
	if err != nil {
		return nil, err
	}
	out := make(map[string]string, len(members))
	var strangers []string
	for _, m := range members {
		peer, ok := peers[m]
		if !ok || blocked[m] {
			return nil, errMessagingUnavailable()
		}
		// A mute, a request waiting and the pause after a removal answer before anything
		// else; the one hourly cap on strangers is held once for everyone added, below.
		var before *repository.MemberRow
		if row, ok := prior[m]; ok {
			before = &row
		}
		if err := s.requestGate(ctx, tx, p.AccountID, m, related(followsMe[m], shared[m]), before); err != nil {
			return nil, err
		}
		state, err := groupState(me, peer, followsMe[m], shared[m], s.now())
		if err != nil {
			return nil, err
		}
		if !followsMe[m] {
			strangers = append(strangers, m)
		}
		out[m] = state
	}
	return out, s.strangerLimit(ctx, tx, p.AccountID, strangers)
}

// requestOpen reports a request from `from` that `account` has not answered,
// read with row-level security lifted: the adder may not read the other side's rows.
func (s *Services) requestOpen(ctx context.Context, tx pgx.Tx, from, account string) (open bool, err error) {
	err = repository.Bypass(ctx, tx, func() (err error) {
		open, err = repository.RequestOpenFrom(ctx, tx, from, account)
		return err
	})
	return open, err
}

// strangerLimit holds the one hourly cap on people who do not follow the sender:
// each one reached by a direct message or put into a group counts as a new
// conversation with a stranger.
func (s *Services) strangerLimit(ctx context.Context, tx pgx.Tx, me string, adding []string) error {
	if len(adding) == 0 {
		return nil
	}
	noteStrangers(ctx, adding...) // counted before the cap answers: a throttled attempt is still an attempt (fan-out)
	direct, err := repository.ConversationsStartedSince(ctx, tx, me, time.Hour, true)
	if err != nil {
		return err
	}
	groups, err := repository.GroupStrangersAdded(ctx, tx, me, time.Hour)
	if err != nil {
		return err
	}
	if direct+groups+len(adding) > strangerChatsPerHour {
		return rateLimited(time.Hour, "Too many new conversations with people who don't follow you; try again later")
	}
	return nil
}

// ── Members ─────────────────────────────────────────────────────────────

// AddMembers is POST /conversations/{id}/members: the group owner adds people.
func (s *Services) AddMembers(ctx context.Context, p *Principal, id string, accounts []string) (*model.Conversation, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	ctx, fan := withFanout(ctx)
	defer s.flushFanout(ctx, p, fan)
	var members []string
	seen := map[string]bool{p.AccountID: true}
	for _, a := range accounts {
		a = strings.ToLower(strings.TrimSpace(a))
		if !validID(a) {
			return nil, invalid("members must be account ids")
		}
		if !seen[a] {
			seen[a] = true
			members = append(members, a)
		}
	}
	var out *model.Conversation
	var ping pingList
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		if err := s.lockRequests(ctx, tx, p.AccountID, members...); err != nil {
			return err
		}
		c, err := s.loadConversation(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if len(members) == 0 {
			return invalid("Add at least one person")
		}
		if c.MyState != conversationStateActive {
			return errMessagingUnavailable()
		}
		if c.Kind != conversationKindGroup {
			return invalid("Only a group takes new people")
		}
		if c.MyRole != "owner" {
			return newErr(http.StatusForbidden, "forbidden", "Only the group owner can add people")
		}
		current, err := repository.MembersOf(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		in := map[string]bool{}
		gone := map[string]repository.MemberRow{}
		for _, m := range current {
			if m.State == conversationStateActive || m.State == conversationStateRequest {
				in[m.AccountID] = true
			} else {
				gone[m.AccountID] = m
			}
		}
		var fresh []string
		for _, m := range members {
			if !in[m] {
				fresh = append(fresh, m)
			}
		}
		if len(in)+len(fresh) > groupMembersMax {
			return errConversationFull()
		}
		if len(fresh) > 0 {
			peers, err := repository.PeersByID(ctx, tx, append([]string{p.AccountID}, fresh...))
			if err != nil {
				return err
			}
			states, err := s.memberStates(ctx, tx, p, peers, fresh, gone)
			if err != nil {
				return err
			}
			names := make([]string, 0, len(fresh))
			for _, m := range fresh {
				_, again := gone[m]
				if err := s.putMember(ctx, tx, c.ID, m, "member", states[m], p.AccountID, again); err != nil {
					return err
				}
				names = append(names, peers[m].DisplayName)
			}
			line, err := s.systemLine(ctx, tx, c.ID, fmt.Sprintf("%s added %s", peers[p.AccountID].DisplayName, joinNames(names)))
			if err != nil {
				return err
			}
			ping.add(c.ID, line.ID, append(fresh, activeOthers(current, p.AccountID)...)...)
		}
		out, err = s.conversationView(ctx, tx, p, c)
		return err
	})
	if err == nil {
		ping.send(ctx, s)
	}
	return out, err
}

func activeOthers(members []repository.MemberRow, me string) []string {
	var out []string
	for _, m := range members {
		if m.AccountID != me && (m.State == conversationStateActive || m.State == conversationStateRequest) {
			out = append(out, m.AccountID)
		}
	}
	return out
}

func joinNames(names []string) string {
	switch len(names) {
	case 0:
		return ""
	case 1:
		return names[0]
	}
	return strings.Join(names[:len(names)-1], ", ") + " and " + names[len(names)-1]
}

// RemoveMember is DELETE /conversations/{id}/members/{account}: the owner
// removes someone, or a member leaves (their own id).
func (s *Services) RemoveMember(ctx context.Context, p *Principal, id, account string) error {
	if !validID(account) {
		return repository.ErrNotFound
	}
	account = strings.ToLower(account)
	var ping pingList
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, id)
		if err != nil {
			return err
		}
		if c.Kind != conversationKindGroup {
			return invalid("You can't leave a direct conversation")
		}
		// The group's rows are held, in one order, before anything is read from them: two
		// calls on the same rows (a leave, a removal, an accept) run one after the other.
		if err := repository.LockMembers(ctx, tx, c.ID); err != nil {
			return err
		}
		if c, err = s.loadConversation(ctx, tx, p, id); err != nil {
			return err
		}
		if c.MyState != conversationStateActive && c.MyState != conversationStateRequest {
			return repository.ErrNotFound
		}
		members, err := repository.MembersOf(ctx, tx, c.ID)
		if err != nil {
			return err
		}
		var target *repository.MemberRow
		for i := range members {
			if members[i].AccountID == account && (members[i].State == conversationStateActive || members[i].State == conversationStateRequest) {
				target = &members[i]
			}
		}
		if target == nil {
			return repository.ErrNotFound
		}
		leaving := account == p.AccountID
		if !leaving && c.MyRole != "owner" {
			return newErr(http.StatusForbidden, "forbidden", "Only the group owner can remove people")
		}
		state, verb := conversationStateRemoved, "removed"
		if leaving {
			state, verb = conversationStateLeft, "left the group"
		}
		// The owner leaving hands the group to whoever has been in it longest,
		// while still its owner: a member who has left changes no role.
		if leaving && c.MyRole == "owner" {
			for _, m := range members {
				if m.AccountID != account && m.State == conversationStateActive {
					if err := repository.SetMemberRole(ctx, tx, c.ID, m.AccountID, "owner"); err != nil {
						return err
					}
					break
				}
			}
			if err := repository.SetMemberRole(ctx, tx, c.ID, account, "member"); err != nil {
				return err
			}
		}
		declining := leaving && target.State == conversationStateRequest
		var moved bool
		if declining {
			moved, err = repository.DeclineMember(ctx, tx, c.ID, account)
		} else {
			moved, err = repository.MoveMember(ctx, tx, c.ID, account, []string{conversationStateActive, conversationStateRequest}, state)
		}
		if err != nil {
			return err
		}
		if !moved {
			return repository.ErrNotFound // moved by another call first
		}
		if declining {
			// Leaving a request is declining it: the account that put them there is muted,
			// and is told nothing, neither by a line in the group nor by a ping.
			if err := repository.ReadConversationNotifications(ctx, tx, account, c.ID); err != nil {
				return err
			}
			if sender := requesterOf(c, members, account); sender != "" && sender != account {
				if err := repository.PutMute(ctx, tx, account, sender, s.now().Add(declineMute)); err != nil {
					return err
				}
			}
			return nil
		}
		peers, err := repository.PeersByID(ctx, tx, []string{p.AccountID, account})
		if err != nil {
			return err
		}
		text := fmt.Sprintf("%s %s", peers[p.AccountID].DisplayName, verb)
		if !leaving {
			text = fmt.Sprintf("%s removed %s", peers[p.AccountID].DisplayName, peers[account].DisplayName)
		}
		line, err := s.systemLine(ctx, tx, c.ID, text)
		if err != nil {
			return err
		}
		to := activeOthers(members, p.AccountID)
		if !leaving {
			to = append(to, account)
		}
		ping.add(c.ID, line.ID, to...)
		return nil
	})
	if err == nil {
		ping.send(ctx, s)
	}
	return err
}

// pingList collects pings to send once the transaction commits.
type pingList struct {
	items []pingItem
}

type pingItem struct {
	accounts     []string
	conversation string
	message      string
}

func (l *pingList) add(conv, message string, accounts ...string) {
	if len(accounts) == 0 {
		return
	}
	sort.Strings(accounts)
	l.items = append(l.items, pingItem{accounts: accounts, conversation: conv, message: message})
}

func (l *pingList) send(ctx context.Context, s *Services) {
	for _, it := range l.items {
		s.ping(ctx, it.accounts, it.conversation, it.message)
	}
}
