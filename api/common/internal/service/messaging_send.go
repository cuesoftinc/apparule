package service

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// MessageInput is POST /conversations/{id}/messages. ClientKey is the
// Idempotency-Key. Reaction and the story_reply kind are for the stories
// domain, which sends them through SendDirect.
type MessageInput struct {
	Kind    string `json:"kind"`
	Body    string `json:"body"`
	MediaID string `json:"media_id"`
	// MediaIDs are a photo message's images in order (at most maxPhotos); MediaID alone is one.
	MediaIDs  []string `json:"media_ids"`
	SharedRef *struct {
		Type string `json:"type"`
		ID   string `json:"id"`
	} `json:"shared_ref"`
	ReplyToID string `json:"reply_to_id"`
	Reaction  string `json:"-"`
	ClientKey string `json:"-"`
}

var reactions = map[string]bool{"love": true, "fire": true, "clap": true, "laugh": true, "wow": true, "sad": true}

// maxPhotos is how many photos one message carries.
const maxPhotos = 10

// checkPhotoIDs refuses, before anything is read or copied, a photo list that
// is empty, too long, repeats a photo or names something that is not an id.
func checkPhotoIDs(ids []string) error {
	if len(ids) == 0 {
		return invalid("An image message names the image you uploaded")
	}
	if len(ids) > maxPhotos {
		return invalid(fmt.Sprintf("A message carries at most %d photos", maxPhotos))
	}
	seen := map[string]bool{}
	for _, id := range ids {
		if !validID(id) || seen[id] {
			return invalid("An image message names each image you uploaded once")
		}
		seen[id] = true
	}
	return nil
}

// stagedImage is an uploaded image copied to its place before the message commits.
type stagedImage struct {
	ID     string
	TmpKey string
	Dst    string
}

func (in MessageInput) clean() MessageInput {
	in.Body = strings.TrimSpace(in.Body)
	in.MediaID = strings.ToLower(strings.TrimSpace(in.MediaID))
	in.ReplyToID = strings.ToLower(strings.TrimSpace(in.ReplyToID))
	ids := make([]string, 0, len(in.MediaIDs)+1)
	for _, id := range in.MediaIDs {
		if id = strings.ToLower(strings.TrimSpace(id)); id != "" {
			ids = append(ids, id)
		}
	}
	if len(ids) == 0 && in.MediaID != "" {
		ids = append(ids, in.MediaID)
	}
	if len(ids) > 0 {
		in.MediaID = ids[0]
	}
	in.MediaIDs = ids
	return in
}

func sameMessage(m *repository.ChatMessageRow, in MessageInput) bool {
	if m.DeletedAt != nil {
		return m.Kind == in.Kind
	}
	ref := in.SharedRef
	switch {
	case m.Kind != in.Kind, deref(m.Body) != in.Body, deref(m.MediaID) != in.MediaID, deref(m.ReplyToID) != in.ReplyToID:
		return false
	case in.Kind == "image" && !slices.Equal(m.AttachIDs, in.MediaIDs):
		return false
	case (m.SharedRef == nil) != (ref == nil):
		return false
	case ref != nil && (m.SharedRef.Type != ref.Type || m.SharedRef.ID != strings.ToLower(ref.ID)):
		return false
	}
	return true
}

// SendMessage is POST /conversations/{id}/messages.
func (s *Services) SendMessage(ctx context.Context, p *Principal, convID string, in MessageInput) (*model.ChatMessage, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	switch in.Kind {
	case "text", "image", "shared_post", "shared_reel", "shared_story":
	default:
		return nil, invalid("kind is text, image, shared_post, shared_reel or shared_story")
	}
	ctx, fan := withFanout(ctx)
	defer s.flushFanout(ctx, p, fan)
	return s.sendOne(ctx, p, convID, in)
}

func (s *Services) sendOne(ctx context.Context, p *Principal, convID string, in MessageInput) (*model.ChatMessage, error) {
	in = in.clean()
	var staged []stagedImage
	if in.Kind == "image" {
		var err error
		if staged, err = s.stageImage(ctx, p, convID, in); err != nil {
			return nil, err
		}
	}
	var out *model.ChatMessage
	var key []string
	var ping pingList
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		ping = pingList{}
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		row, err := s.sendTx(ctx, tx, p, c, in, &ping, staged)
		if err != nil {
			return err
		}
		out, key, err = s.hydrateOne(ctx, tx, p, row)
		return err
	})
	if err != nil {
		for _, st := range staged {
			s.dropUnreferenced(ctx, st.Dst)
		}
		return nil, err
	}
	for _, st := range staged {
		_ = s.Store.Delete(ctx, st.TmpKey)
	}
	ping.send(ctx, s)
	return s.signed(ctx, out, key)
}

// stageImage checks the image a message names and, when it is still in the
// upload area, copies it to the conversation's folder before any transaction
// holds a connection (the same two steps as an order's attachment).
func (s *Services) stageImage(ctx context.Context, p *Principal, convID string, in MessageInput) ([]stagedImage, error) {
	if err := checkPhotoIDs(in.MediaIDs); err != nil {
		return nil, err
	}
	var staged []stagedImage
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		staged = nil
		if in.ClientKey != "" {
			if _, err := repository.MessageByClientKey(ctx, tx, p.AccountID, in.ClientKey); err == nil {
				return nil // a replay: sendTx returns the message that was stored
			} else if !errors.Is(err, repository.ErrNotFound) {
				return err
			}
		}
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		for _, id := range in.MediaIDs {
			if !validID(id) {
				return invalid("An image message names the image you uploaded")
			}
			a, err := s.attachmentFor(ctx, tx, p, c, id)
			if err != nil {
				return err
			}
			if a.Stage == "tmp" {
				staged = append(staged, stagedImage{ID: a.ID, TmpKey: a.Key, Dst: fmt.Sprintf("%s/messages/%s/%s.jpg", s.Store.Prefix(), c.ID, a.ID)})
			}
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	for i, st := range staged {
		if err := s.Store.Copy(ctx, st.TmpKey, st.Dst); err != nil {
			for _, done := range staged[:i] {
				s.dropUnreferenced(ctx, done.Dst)
			}
			return nil, err
		}
	}
	return staged, nil
}

func (s *Services) attachmentFor(ctx context.Context, tx pgx.Tx, p *Principal, c *repository.ConvRow, mediaID string) (*repository.AttachmentMedia, error) {
	a, err := repository.GetAttachmentMedia(ctx, tx, mediaID)
	if errors.Is(err, repository.ErrNotFound) || (err == nil && (a.AccountID != p.AccountID || a.ConversationID != c.ID || a.Used || a.Kind != "attachment")) {
		return nil, invalid("Attach an image you uploaded for this conversation")
	}
	return a, err
}

// SendDirect is how another domain sends into the direct conversation with an
// account (a story reply, D67): the conversation is opened if there is none and
// every rule of a first message and of Requests applies.
func (s *Services) SendDirect(ctx context.Context, p *Principal, toAccountID string, in MessageInput) (*model.ChatMessage, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	toAccountID = strings.ToLower(strings.TrimSpace(toAccountID))
	if !validID(toAccountID) || toAccountID == p.AccountID {
		return nil, errMessagingUnavailable()
	}
	ctx, fan := withFanout(ctx)
	defer s.flushFanout(ctx, p, fan)
	in = in.clean()
	if in.Kind == "image" {
		return nil, invalid("An image goes through a conversation's attachment ticket")
	}
	var out *model.ChatMessage
	var ping pingList
	var err error
	for attempt := 0; attempt < 2; attempt++ {
		ping = pingList{}
		err = s.as(ctx, p, func(tx pgx.Tx) error {
			c, _, err := s.openDirect(ctx, tx, p, toAccountID)
			if err != nil {
				return err
			}
			row, err := s.sendTx(ctx, tx, p, c, in, &ping, nil)
			if err != nil {
				return err
			}
			var key []string
			out, key, err = s.hydrateOne(ctx, tx, p, row)
			_ = key
			return err
		})
		if !errors.Is(err, repository.ErrConflict) {
			break
		}
	}
	if err != nil {
		return nil, err
	}
	ping.send(ctx, s)
	return out, nil
}

// sendTx stores one message in a conversation the caller belongs to and does
// everything that follows from it: the request rules, rate limits,
// notifications and pings.
func (s *Services) sendTx(ctx context.Context, tx pgx.Tx, p *Principal, c *repository.ConvRow, in MessageInput, ping *pingList, staged []stagedImage) (*repository.ChatMessageRow, error) {
	in = in.clean()
	if in.ClientKey != "" {
		m, err := repository.MessageByClientKey(ctx, tx, p.AccountID, in.ClientKey)
		switch {
		case err == nil:
			if m.ConversationID != c.ID || !sameMessage(m, in) {
				return nil, conflict("idempotency_conflict", "Idempotency key reused with a different payload")
			}
			return m, nil
		case !errors.Is(err, repository.ErrNotFound):
			return nil, err
		}
	}
	members, err := repository.MembersOf(ctx, tx, c.ID)
	if err != nil {
		return nil, err
	}
	// Every check below counts what the sender already wrote (one message to a
	// request, the minute's cap, the hour's caps, the day's): they are read one
	// send at a time, before the first write.
	var waiting []string
	for _, m := range members {
		if m.AccountID != p.AccountID && m.State != conversationStateActive {
			waiting = append(waiting, m.AccountID)
		}
	}
	if err := s.lockRequests(ctx, tx, p.AccountID, waiting...); err != nil {
		return nil, err
	}
	if c.Kind == conversationKindDirect && (c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved) {
		// Someone who declined sees only their own row until they are back in.
		if err := s.reopen(ctx, tx, p, c); err != nil {
			return nil, err
		}
		c.MyState = conversationStateActive
	}
	ids := make([]string, len(members))
	for i, m := range members {
		ids[i] = m.AccountID
	}
	peers, err := repository.PeersByID(ctx, tx, ids)
	if err != nil {
		return nil, err
	}
	me, ok := peers[p.AccountID]
	if !ok {
		return nil, errMessagingUnavailable()
	}
	now := s.now()
	var others []repository.MemberRow
	for _, m := range members {
		if m.AccountID != p.AccountID {
			others = append(others, m)
		}
	}
	otherIDs := make([]string, len(others))
	for i, o := range others {
		otherIDs[i] = o.AccountID
	}
	followsMe, err := repository.FollowersAmong(ctx, tx, otherIDs, p.AccountID)
	if err != nil {
		return nil, err
	}
	strangerDirect := false
	var strangers []string // who does not follow the sender: counted for the fan-out flag
	if c.Kind == conversationKindDirect {
		if len(others) != 1 {
			return nil, errMessagingUnavailable()
		}
		o := others[0]
		peer, ok := peers[o.AccountID]
		if !ok || peer.Unavailable {
			return nil, errMessagingUnavailable()
		}
		blocked, err := repository.BlockedAmong(ctx, tx, p.AccountID, otherIDs)
		if err != nil {
			return nil, err
		}
		if blocked[o.AccountID] {
			return nil, errMessagingUnavailable()
		}
		strangerDirect = !followsMe[o.AccountID]
		if strangerDirect {
			strangers = append(strangers, o.AccountID)
		}
		if err := s.reopen(ctx, tx, p, c); err != nil {
			return nil, err
		}
		switch o.State {
		case conversationStateActive:
			if me.Restricted(now) && !followsMe[o.AccountID] {
				return nil, errMessagingUnavailable()
			}
		case conversationStateRequest:
			since := c.CreatedAt
			if created, _, found, err := s.muteOf(ctx, tx, o.AccountID, p.AccountID); err != nil {
				return nil, err
			} else if found {
				since = created
			}
			if n, err := repository.SentSince(ctx, tx, c.ID, p.AccountID, since); err != nil {
				return nil, err
			} else if n >= 1 {
				return nil, errRequestPending()
			}
		default: // the other side declined or hid it
			state, err := s.reopenDeclined(ctx, tx, me, peer, followsMe[o.AccountID], c.ID)
			if err != nil {
				return nil, err
			}
			for i := range others {
				others[i].State = state
			}
		}
	} else {
		switch c.MyState {
		case conversationStateRequest:
			if err := s.acceptOwn(ctx, tx, c.ID, p.AccountID); err != nil {
				return nil, err
			}
			if err := repository.ReadConversationNotifications(ctx, tx, p.AccountID, c.ID); err != nil {
				return nil, err
			}
		case conversationStateActive:
		default:
			return nil, errMessagingUnavailable()
		}
		if me.Restricted(now) {
			for _, o := range others {
				if o.State == conversationStateActive && !followsMe[o.AccountID] {
					return nil, errMessagingUnavailable()
				}
			}
		}
		// A group is a request to each person in Requests who does not follow
		// the sender: one message each until they accept (D71).
		for _, o := range others {
			if o.State != conversationStateRequest || followsMe[o.AccountID] {
				continue
			}
			strangerDirect = true
			strangers = append(strangers, o.AccountID)
			if n, err := repository.SentSince(ctx, tx, c.ID, p.AccountID, o.RequestSince()); err != nil {
				return nil, err
			} else if n >= 1 {
				return nil, errRequestPending()
			}
		}
	}
	if n, err := repository.MessagesSentSince(ctx, tx, p.AccountID, time.Minute); err != nil {
		return nil, err
	} else if n >= messagesPerMinute {
		return nil, rateLimited(time.Minute, "You're sending messages too fast; try again shortly")
	}
	if strangerDirect {
		noteStrangers(ctx, strangers...)
	}
	if strangerDirect && in.Body != "" {
		if n, err := repository.SameBodyToStrangers(ctx, tx, p.AccountID, in.Body, time.Hour); err != nil {
			return nil, err
		} else if n >= sameTextToStrangersPerHr {
			return nil, rateLimited(time.Hour, "You've sent that to a lot of people who don't follow you; try again later")
		}
	}
	nm, err := s.checkContent(ctx, tx, p, c, in, staged)
	if err != nil {
		return nil, err
	}
	row, err := repository.AddMessage(ctx, tx, nm)
	if err != nil {
		return nil, err
	}
	if err := s.notifyMembers(ctx, tx, me, c, others, peers, row); err != nil {
		return nil, err
	}
	var to []string
	for _, o := range others {
		if o.State == conversationStateActive || o.State == conversationStateRequest {
			to = append(to, o.AccountID)
		}
	}
	ping.add(c.ID, row.ID, to...)
	return row, nil
}

// acceptOwn moves the caller's own request to Active: a request answered by
// another call in the meantime is a conflict, never a failed write.
func (s *Services) acceptOwn(ctx context.Context, tx pgx.Tx, conv, account string) error {
	moved, err := repository.MoveMember(ctx, tx, conv, account, []string{conversationStateRequest}, conversationStateActive)
	if err != nil {
		return err
	}
	if !moved {
		return conflict("request_changed", "That request just changed; try again")
	}
	return nil
}

// reopen brings a direct conversation back for a caller who hid it by
// declining, and makes a reply to a request accept it.
func (s *Services) reopen(ctx context.Context, tx pgx.Tx, p *Principal, c *repository.ConvRow) error {
	switch c.MyState {
	case conversationStateLeft, conversationStateRemoved:
		if err := s.setMemberState(ctx, tx, c.ID, p.AccountID, conversationStateActive); err != nil {
			return err
		}
	case conversationStateRequest:
		if err := s.acceptOwn(ctx, tx, c.ID, p.AccountID); err != nil {
			return err
		}
		return repository.ReadConversationNotifications(ctx, tx, p.AccountID, c.ID)
	default:
		return nil
	}
	members, err := repository.MembersOf(ctx, tx, c.ID)
	if err != nil {
		return err
	}
	for _, m := range members {
		if m.AccountID != p.AccountID {
			if err := repository.DropMute(ctx, tx, p.AccountID, m.AccountID); err != nil {
				return err
			}
		}
	}
	return nil
}

// checkContent validates what a message carries and builds the row to store.
func (s *Services) checkContent(ctx context.Context, tx pgx.Tx, p *Principal, c *repository.ConvRow, in MessageInput, staged []stagedImage) (repository.NewMessage, error) {
	sender := p.AccountID
	nm := repository.NewMessage{ConversationID: c.ID, SenderID: &sender, Kind: in.Kind}
	if in.ClientKey != "" {
		nm.ClientKey = &in.ClientKey
	}
	if runeLen(in.Body) > messageRunesMax {
		return nm, invalid("A message is at most 1000 characters")
	}
	if in.Body != "" {
		nm.Body = &in.Body
	}
	switch in.Kind {
	case "text":
		if in.Body == "" {
			return nm, invalid("A message is 1 to 1000 characters")
		}
	case "image":
		if err := checkPhotoIDs(in.MediaIDs); err != nil {
			return nm, err
		}
		for _, id := range in.MediaIDs {
			a, err := s.attachmentFor(ctx, tx, p, c, id)
			if err != nil {
				return nm, err
			}
			if a.Stage == "tmp" {
				i := slices.IndexFunc(staged, func(st stagedImage) bool { return st.ID == a.ID })
				if i < 0 {
					return nm, errors.New("image not staged")
				}
				if err := repository.ConfirmMedia(ctx, tx, a.ID, staged[i].Dst); err != nil {
					return nm, err
				}
			}
		}
		nm.MediaID = &in.MediaIDs[0]
		nm.MediaIDs = in.MediaIDs
	case "shared_post", "shared_reel", "shared_story", "story_reply":
		if in.SharedRef == nil || !validID(in.SharedRef.ID) {
			return nm, invalid("Name the item you are sharing")
		}
		ref := model.SharedRef{Type: in.SharedRef.Type, ID: strings.ToLower(in.SharedRef.ID)}
		want := map[string]string{"shared_post": "post", "shared_reel": "reel", "shared_story": "story", "story_reply": "story"}[in.Kind]
		if ref.Type != want {
			return nm, invalid("shared_ref does not match the kind")
		}
		var ok bool
		var err error
		switch ref.Type {
		case "story":
			ok, err = repository.StoryShareable(ctx, tx, ref.ID, p.AccountID)
		case "reel":
			ok, err = repository.PostShareable(ctx, tx, ref.ID, p.AccountID, []string{"reel", "replay"})
		default:
			ok, err = repository.PostShareable(ctx, tx, ref.ID, p.AccountID, []string{"image"})
		}
		if err != nil {
			return nm, err
		}
		if !ok {
			return nm, invalid("That isn't available to share")
		}
		nm.SharedRef = &ref
		if in.Kind == "story_reply" {
			if in.Reaction != "" {
				if !reactions[in.Reaction] {
					return nm, invalid("reaction is love, fire, clap, laugh, wow or sad")
				}
				nm.Reaction = &in.Reaction
			}
			if nm.Body == nil && nm.Reaction == nil {
				return nm, invalid("A story reply is a message or a reaction")
			}
		}
	default:
		return nm, invalid("That kind of message can't be sent")
	}
	if in.ReplyToID != "" {
		if !validID(in.ReplyToID) {
			return nm, invalid("reply_to_id must be a message id")
		}
		if _, err := repository.ChatMessageByID(ctx, tx, c.ID, in.ReplyToID); err != nil {
			if errors.Is(err, repository.ErrNotFound) {
				return nm, invalid("You can only reply to a message in this conversation")
			}
			return nm, err
		}
		nm.ReplyToID = &in.ReplyToID
	}
	return nm, nil
}

// notifyMembers writes the in-app row for each recipient and queues the push
// (D82): messages push at once unless muted; a request never pushes, and its
// text carries no message body (D70, engineering.md §5). The recipient's
// Messages switch off writes neither the row nor the push.
func (s *Services) notifyMembers(ctx context.Context, tx pgx.Tx, from repository.Peer, c *repository.ConvRow, others []repository.MemberRow, peers map[string]repository.Peer, row *repository.ChatMessageRow) error {
	if row.Kind == "system" {
		return nil
	}
	ids := make([]string, len(others))
	for i, o := range others {
		ids[i] = o.AccountID
	}
	blocked, err := repository.BlockedAmong(ctx, tx, from.ID, ids)
	if err != nil {
		return err
	}
	actor := &model.Actor{Username: from.Username, AvatarURL: from.AvatarURL, AccountID: from.ID}
	plain := &model.Actor{Username: stripLinks(from.Username), AvatarURL: from.AvatarURL, AccountID: from.ID} // no link is live in Requests
	now := s.now()
	for _, o := range others {
		if blocked[o.AccountID] {
			continue
		}
		var kind string
		var text func(string) string
		push := false
		who := actor
		switch o.State {
		case conversationStateRequest:
			kind, text, who = "message_request", say("n.message_request", "name", stripLinks(from.DisplayName)), plain
		case conversationStateActive:
			kind = "message"
			if c.Kind == conversationKindGroup {
				text = func(lang string) string {
					return i18n.T(lang, "n.message_group", "name", from.DisplayName, "group", groupLabel(lang, c.Title))
				}
			} else {
				text = say("n.message_direct", "name", from.DisplayName)
			}
			push = o.MutedUntil == nil || !o.MutedUntil.After(now)
		default:
			continue
		}
		if err := repository.Bypass(ctx, tx, func() error {
			to, err := repository.LoadAccountNotify(ctx, tx, o.AccountID)
			if err != nil {
				return err
			}
			if !prefFor(kind, to.Prefs) {
				return nil
			}
			id, at, err := repository.PutMessageNotification(ctx, tx, repository.NewNotification{
				AccountID: o.AccountID, Kind: kind, PayloadRef: c.ID, Text: text(to.Language), Actor: who})
			if err != nil || !push {
				return err
			}
			tokens, err := repository.DeviceTokens(ctx, tx, o.AccountID)
			if err != nil {
				return err
			}
			if tokens == nil {
				tokens = []string{}
			}
			return repository.Enqueue(ctx, tx, kafka.EventNotificationsCreated, o.AccountID, map[string]any{
				"notification_id": id, "account_id": o.AccountID, "kind": kind, "created_at": at.UTC().Format(time.RFC3339Nano),
				"ref": map[string]string{"kind": "conversation", "id": c.ID}, "text": text(to.Language),
				"recipient": map[string]any{"push_tokens": tokens, "display_name": to.DisplayName, "language": i18n.Of(to.Language)},
			})
		}); err != nil {
			return err
		}
	}
	return nil
}

func groupLabel(lang string, title *string) string {
	if title != nil && *title != "" {
		return *title
	}
	return i18n.T(lang, "n.group_untitled")
}

// ── Reading messages ────────────────────────────────────────────────────

// hydrate turns stored messages into the API shape for a viewer: senders,
// shared items that are still there, and, in the Requests folder, no image
// and no link from others.
func (s *Services) hydrate(ctx context.Context, tx pgx.Tx, viewer string, withhold bool, rows []repository.ChatMessageRow) ([]model.ChatMessage, [][]string, error) {
	senderIDs := map[string]bool{}
	var refs []model.SharedRef
	var quoteIDs []string
	for _, r := range rows {
		if r.ReplyToID != nil {
			quoteIDs = append(quoteIDs, *r.ReplyToID)
		}
		if r.SenderID != nil {
			senderIDs[*r.SenderID] = true
		}
		if r.SharedRef != nil {
			refs = append(refs, *r.SharedRef)
		}
	}
	ids := make([]string, 0, len(senderIDs))
	for id := range senderIDs {
		ids = append(ids, id)
	}
	peers, err := repository.PeersByID(ctx, tx, ids)
	if err != nil {
		return nil, nil, err
	}
	available, err := repository.SharedAvailable(ctx, tx, viewer, refs)
	if err != nil {
		return nil, nil, err
	}
	messageIDs := make([]string, len(rows))
	for i, r := range rows {
		messageIDs[i] = r.ID
	}
	counts, own, err := repository.ReactionsOf(ctx, tx, viewer, messageIDs)
	if err != nil {
		return nil, nil, err
	}
	quoted, err := repository.QuotedMessages(ctx, tx, viewer, quoteIDs)
	if err != nil {
		return nil, nil, err
	}
	quotedPeers := map[string]repository.Peer{}
	var quotedSenders []string
	for _, q := range quoted {
		if q.SenderID != nil {
			if _, ok := peers[*q.SenderID]; !ok {
				quotedSenders = append(quotedSenders, *q.SenderID)
			}
		}
	}
	if len(quotedSenders) > 0 {
		if quotedPeers, err = repository.PeersByID(ctx, tx, quotedSenders); err != nil {
			return nil, nil, err
		}
	}
	out := make([]model.ChatMessage, len(rows))
	keys := make([][]string, len(rows))
	for i, r := range rows {
		m := model.ChatMessage{ID: r.ID, ConversationID: r.ConversationID, Kind: r.Kind, Body: r.Body, Reaction: r.Reaction,
			ReplyToID: r.ReplyToID, CreatedAt: r.CreatedAt, Deleted: r.DeletedAt != nil}
		if r.DeletedAt == nil {
			m.Reactions = counts[r.ID]
			if emoji, ok := own[r.ID]; ok {
				m.MyReaction = &emoji
			}
		}
		mine := r.SenderID != nil && *r.SenderID == viewer
		if r.SenderID != nil {
			if peer, ok := peers[*r.SenderID]; ok {
				ref := peer.AccountRef
				if withhold && !mine {
					ref = plainRef(ref)
				}
				m.Sender = &ref
			}
		}
		if withhold && !mine {
			if m.Body != nil {
				b := stripLinks(*m.Body)
				m.Body = &b
			}
		} else if len(r.AttachKeys) > 0 {
			keys[i] = r.AttachKeys
			for _, id := range r.AttachIDs {
				m.Attachments = append(m.Attachments, model.MessageAttachment{ID: id})
			}
		}
		if r.ReplyToID != nil && r.DeletedAt == nil {
			if q, ok := quoted[*r.ReplyToID]; ok {
				quote := &model.ReplyQuote{ID: q.ID, Kind: q.Kind, Deleted: q.Deleted}
				// Links are withheld by who wrote the quoted message, not who replies.
				plain := withhold && (q.SenderID == nil || *q.SenderID != viewer)
				if !q.Deleted {
					quote.Preview = quotePreview(q, plain)
				}
				if q.SenderID != nil && !q.Deleted {
					peer, ok := peers[*q.SenderID]
					if !ok {
						peer, ok = quotedPeers[*q.SenderID]
					}
					if ok {
						ref := peer.AccountRef
						if plain {
							ref = plainRef(ref)
						}
						quote.Sender = &ref
					}
				}
				m.ReplyTo = quote
			}
		}
		if r.SharedRef != nil {
			ref := *r.SharedRef
			ok := available[ref.ID]
			ref.Available = &ok
			m.SharedRef = &ref
		}
		out[i] = m
	}
	return out, keys, nil
}

// quotePreviewRunes is how much of a quoted message a reply carries.
const quotePreviewRunes = 120

// quotePreview is the short line a reply shows for the message it quotes.
func quotePreview(q repository.QuotedRow, plain bool) string {
	if q.Body != nil && *q.Body != "" {
		b := *q.Body
		if plain {
			b = stripLinks(b)
		}
		if r := []rune(b); len(r) > quotePreviewRunes {
			b = string(r[:quotePreviewRunes]) + "…"
		}
		return b
	}
	switch q.Kind {
	case "image":
		if q.Photos > 1 {
			return fmt.Sprintf("%d photos", q.Photos)
		}
		return "Photo"
	case "shared_post":
		return "Shared a look"
	case "shared_reel":
		return "Shared a Reel"
	case "shared_story", "story_reply":
		return "Story"
	}
	return ""
}

func (s *Services) hydrateOne(ctx context.Context, tx pgx.Tx, p *Principal, row *repository.ChatMessageRow) (*model.ChatMessage, []string, error) {
	msgs, keys, err := s.hydrate(ctx, tx, p.AccountID, false, []repository.ChatMessageRow{*row})
	if err != nil {
		return nil, nil, err
	}
	return &msgs[0], keys[0], nil
}

// signed adds the signed URL of a message's image once the transaction is closed.
func (s *Services) signed(ctx context.Context, m *model.ChatMessage, keys []string) (*model.ChatMessage, error) {
	for i, key := range keys {
		url, err := s.Store.SignedURL(ctx, key, mediaTTL)
		if err != nil {
			return nil, err
		}
		if i < len(m.Attachments) {
			m.Attachments[i].URL = url
		}
		if i == 0 {
			m.ImageURL = &url
		}
	}
	return m, nil
}

// ListMessages is GET /conversations/{id}/messages: before pages older (newest
// first), after catches up (oldest first), neither starts at the newest.
func (s *Services) ListMessages(ctx context.Context, p *Principal, convID, before, after string, limit int) (model.Page[model.ChatMessage], error) {
	out := model.Page[model.ChatMessage]{Items: []model.ChatMessage{}}
	limit = ClampN(limit)
	before, after = strings.ToLower(strings.TrimSpace(before)), strings.ToLower(strings.TrimSpace(after))
	if (before != "" && after != "") || (before != "" && !validID(before)) || (after != "" && !validID(after)) {
		return out, invalid("Use before or after with a message id")
	}
	var keys [][]string
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		w := repository.MessageWindow{From: c.MyJoinedAt}
		if (c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved) && c.MyLeftAt != nil {
			w.Until = c.MyLeftAt
		}
		var b, a *repository.MessagePos
		if before != "" {
			if b, err = repository.MessagePosition(ctx, tx, c.ID, before); err != nil {
				return invalid("That message is not in this conversation")
			}
		}
		if after != "" {
			if a, err = repository.MessagePosition(ctx, tx, c.ID, after); err != nil {
				return invalid("That message is not in this conversation")
			}
		}
		rows, err := repository.ListChatMessages(ctx, tx, c.ID, w, b, a, limit+1)
		if err != nil {
			return err
		}
		more := len(rows) > limit
		if more {
			rows = rows[:limit]
		}
		if out.Items, keys, err = s.hydrate(ctx, tx, p.AccountID, c.MyState == conversationStateRequest, rows); err != nil {
			return err
		}
		if more && len(rows) > 0 {
			last := rows[len(rows)-1].ID
			out.NextCursor = &last
		}
		return nil
	})
	if err != nil {
		return out, err
	}
	for i := range out.Items {
		if _, err := s.signed(ctx, &out.Items[i], keys[i]); err != nil {
			return out, err
		}
	}
	return out, nil
}

// DeleteMessage is DELETE .../messages/{id}: the sender erases a message for
// everyone and the row stays as a tombstone.
func (s *Services) DeleteMessage(ctx context.Context, p *Principal, convID, messageID string) error {
	if !validID(messageID) {
		return repository.ErrNotFound
	}
	messageID = strings.ToLower(messageID)
	var mediaIDs, mediaKeys []string
	var ping pingList
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		m, err := repository.ChatMessageByID(ctx, tx, c.ID, messageID)
		if err != nil {
			return err
		}
		if m.SenderID == nil || *m.SenderID != p.AccountID {
			return repository.ErrNotFound
		}
		if m.DeletedAt != nil {
			return nil
		}
		mediaIDs, mediaKeys = m.AttachIDs, m.AttachKeys
		// Erasing your own earlier message is yours after you left or were removed
		// too; the database lets only a current member write a message, so the
		// one statement runs with the policy lifted after the sender was checked above.
		erase := func() error { return repository.Tombstone(ctx, tx, c.ID, m.ID) }
		if c.MyState == conversationStateLeft || c.MyState == conversationStateRemoved {
			err = repository.Bypass(ctx, tx, erase)
		} else {
			err = erase()
		}
		if err != nil {
			return err
		}
		for _, id := range mediaIDs {
			if err := repository.DropMedia(ctx, tx, id); err != nil {
				return err
			}
		}
		to, err := s.otherMembers(ctx, tx, c.ID, p.AccountID)
		ping.add(c.ID, m.ID, to...)
		return err
	})
	if err != nil {
		return err
	}
	for _, key := range mediaKeys {
		_ = s.Store.Delete(ctx, key)
	}
	ping.send(ctx, s)
	return nil
}

// MarkConversationRead is POST .../read: the marker only moves forward.
func (s *Services) MarkConversationRead(ctx context.Context, p *Principal, convID, messageID string) error {
	messageID = strings.ToLower(strings.TrimSpace(messageID))
	if !validID(messageID) {
		return invalid("message_id must be a message id")
	}
	return s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		pos, err := repository.MessagePosition(ctx, tx, c.ID, messageID)
		if err != nil {
			return invalid("That message is not in this conversation")
		}
		if err := repository.MarkConversationRead(ctx, tx, c.ID, p.AccountID, *pos, messageID); err != nil {
			return err
		}
		if c.LastMessageID != nil && *c.LastMessageID == messageID {
			return repository.ReadConversationNotifications(ctx, tx, p.AccountID, c.ID)
		}
		return nil
	})
}

// ── Attachments and the realtime ticket ─────────────────────────────────

// StartConversationAttachment reserves one image upload for a conversation
// through the attachment gate kind.
func (s *Services) StartConversationAttachment(ctx context.Context, p *Principal, convID string, count int) (*model.MediaBatch, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if count < 0 || count > maxPhotos {
		return nil, invalid(fmt.Sprintf("A message carries at most %d photos", maxPhotos))
	}
	if count == 0 {
		count = 1
	}
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		if c.MyState != conversationStateActive {
			return errMessagingUnavailable()
		}
		if c.Kind == conversationKindDirect {
			// Whatever state the other side is in: a decline must not show.
			members, err := repository.MembersOf(ctx, tx, c.ID)
			if err != nil {
				return err
			}
			var others []string
			for _, m := range members {
				if m.AccountID != p.AccountID {
					others = append(others, m.AccountID)
				}
			}
			blocked, err := repository.BlockedAmong(ctx, tx, p.AccountID, others)
			if err != nil {
				return err
			}
			if len(others) != 1 || len(blocked) > 0 {
				return errMessagingUnavailable()
			}
		}
		n, err := repository.AttachmentsReservedSince(ctx, tx, p.AccountID, time.Minute)
		if err != nil {
			return err
		}
		if n >= attachmentsPerMinute {
			return rateLimited(time.Minute, "Too many uploads; try again shortly")
		}
		return nil
	})
	if err != nil {
		return nil, err
	}
	batch, err := s.startBatch(ctx, p, "attachment", nil, count)
	if err != nil {
		return nil, err
	}
	if err := s.as(ctx, p, func(tx pgx.Tx) error {
		return repository.ReserveAttachment(ctx, tx, batch.ID, convID, p.AccountID)
	}); err != nil {
		return nil, err
	}
	return batch, nil
}

// RealtimeTicket is POST /realtime/ticket: a 60 second single-use pass for the
// WebSocket (api.md §2.5). Without a realtime service the answer is 503 and
// the app polls.
func (s *Services) RealtimeTicket(ctx context.Context, p *Principal) (*model.RealtimeTicket, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	if s.Config.RealtimeURL == "" || s.Tickets == nil {
		return nil, newErr(http.StatusServiceUnavailable, "realtime_unavailable", "Live updates are not available; the app will check for new messages")
	}
	var out *model.RealtimeTicket
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		n, err := repository.TicketsIssuedSince(ctx, tx, p.AccountID, time.Minute)
		if err != nil {
			return err
		}
		if n >= socketTicketsPerMinute {
			return rateLimited(time.Minute, "Too many connection attempts; try again shortly")
		}
		raw, claims := s.Tickets.IssueSocket(p.AccountID, socketTicketTTL, s.now())
		expires := time.Unix(claims.EXP, 0).UTC()
		if err := repository.RecordTicket(ctx, tx, claims.JTI, p.AccountID, expires); err != nil {
			return err
		}
		out = &model.RealtimeTicket{URL: s.Config.RealtimeURL, Ticket: raw, ExpiresAt: expires}
		return nil
	})
	return out, err
}

// RealtimeAudience is POST /internal/realtime/audience, called by api/realtime
// when `account` types in `conv`: the other accounts that should see it. The
// answer is empty unless the typist is an active member; a requested member, a
// left or removed one, and anyone blocked either way are left out. Typing is
// ephemeral, so it is never shown into a Requests folder.
func (s *Services) RealtimeAudience(ctx context.Context, account, conv string) ([]string, error) {
	if !validID(conv) || !validID(account) {
		return []string{}, nil
	}
	out := []string{}
	err := s.DB.AsAccount(ctx, account, func(tx pgx.Tx) error {
		ids, err := repository.TypingAudience(ctx, tx, conv, account)
		if ids != nil {
			out = ids
		}
		return err
	})
	return out, err
}

// LiveAccess is what api/realtime may do for an account in a live room.
// Allowed lets the socket join and read the room's frames: the room's own gate
// (liveForViewer) and a stream that is live. Hearts also needs what LiveReact
// and PostLiveComment need of a viewer: a live pause, a mute or a degraded
// chat refuses it. Reason names the first refusal.
type LiveAccess struct {
	Allowed bool   `json:"allowed"`
	Hearts  bool   `json:"hearts"`
	Reason  string `json:"reason,omitempty"`
}

// RealtimeLiveAccess is POST /internal/realtime/live-access, called by
// api/realtime before a socket joins a live room or sends hearts into it, and
// again on a timer while it stays.
func (s *Services) RealtimeLiveAccess(ctx context.Context, account, live string) (LiveAccess, error) {
	out := LiveAccess{Reason: "not_found"}
	if !validID(account) || !validUUID(live) {
		return out, nil
	}
	err := s.DB.AsAccount(ctx, account, func(tx pgx.Tx) error {
		p, err := repository.LoadPrincipal(ctx, tx, account)
		if err != nil || p.Suspended || p.DeletionPending {
			out.Reason = "account_disabled"
			return nil
		}
		row, host, err := s.liveForViewer(ctx, tx, p, live)
		if err != nil {
			out.Reason = refusalReason(err)
			return nil
		}
		if row.Status != "live" {
			out.Reason = "not_live"
			return nil
		}
		out = LiveAccess{Allowed: true}
		if !host && p.LiveSuspendedUntil != nil && p.LiveSuspendedUntil.After(s.now()) {
			out.Reason = "live_suspended"
			return nil
		}
		if err := s.chatRefusal(ctx, tx, p, row, host); err != nil {
			out.Reason = refusalReason(err)
			return nil
		}
		out.Hearts = true
		return nil
	})
	return out, err
}

// refusalReason is the short word for a refusal: its details.reason, else its code.
func refusalReason(err error) string {
	var e *Error
	if errors.As(err, &e) {
		if r, ok := e.Details["reason"].(string); ok {
			return r
		}
		return e.Code
	}
	return "not_found"
}

// reactionEmoji are the eight quick reactions of Message Actions.
var reactionEmoji = map[string]bool{"❤️": true, "😂": true, "😮": true, "😍": true, "👏": true, "🔥": true, "😢": true, "🙌": true}

// ReactToMessage is PUT .../messages/{id}/reaction: the caller's one reaction on a
// message of a chat they are in. An empty emoji (or DELETE) takes it back.
func (s *Services) ReactToMessage(ctx context.Context, p *Principal, convID, messageID, emoji string) error {
	if !validID(messageID) {
		return repository.ErrNotFound
	}
	if emoji != "" && !reactionEmoji[emoji] {
		return invalid("Choose one of the quick reactions")
	}
	messageID = strings.ToLower(messageID)
	var ping pingList
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		c, err := s.loadConversation(ctx, tx, p, convID)
		if err != nil {
			return err
		}
		if c.MyState != conversationStateActive {
			return errMessagingUnavailable()
		}
		if emoji != "" {
			// A reaction is a message: a blocked or gone peer gets the answer a send gets.
			members, err := repository.MembersOf(ctx, tx, c.ID)
			if err != nil {
				return err
			}
			ids := make([]string, len(members))
			for i, m := range members {
				ids[i] = m.AccountID
			}
			peers, err := repository.PeersByID(ctx, tx, ids)
			if err != nil {
				return err
			}
			if locked, err := s.locked(ctx, tx, p, c, members, peers); err != nil {
				return err
			} else if locked {
				return errMessagingUnavailable()
			}
		}
		m, err := repository.ChatMessageByID(ctx, tx, c.ID, messageID)
		if err != nil {
			return err
		}
		if m.DeletedAt != nil || m.Kind == "system" {
			return repository.ErrNotFound
		}
		if emoji == "" {
			err = repository.DropReaction(ctx, tx, m.ID, p.AccountID)
		} else {
			err = repository.PutReaction(ctx, tx, c.ID, m.ID, p.AccountID, emoji)
		}
		if err != nil {
			return err
		}
		to, err := s.otherMembers(ctx, tx, c.ID, p.AccountID)
		ping.add(c.ID, m.ID, to...)
		return err
	})
	if err != nil {
		return err
	}
	ping.send(ctx, s)
	return nil
}
