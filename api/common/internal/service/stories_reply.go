package service

import (
	"context"
	"errors"
	"net/http"
	"slices"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/ratelimit"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
)

// storyReactions are the six quick reactions (a dated default, 5 Dec 2026).
var storyReactions = []string{"love", "fire", "clap", "laugh", "wow", "sad"}

func messagingUnavailable() *Error {
	return conflict("messaging_unavailable", "You can't message this account")
}

// StoryReplyInput is POST /stories/{id}/reply: a reply, a quick reaction, or both.
type StoryReplyInput struct {
	Body     *string `json:"body"`
	Reaction *string `json:"reaction"`
}

// ReplyToStory sends a story_reply message in the direct conversation with the
// story's author (D67, D71): never a public comment. One code, 409
// messaging_unavailable, answers every reason a message cannot be sent, so a
// block is never revealed.
func (s *Services) ReplyToStory(ctx context.Context, p *Principal, storyID string, in StoryReplyInput) (*model.StoryReplyMessage, error) {
	if err := active(p); err != nil {
		return nil, err
	}
	var body *string
	if in.Body != nil {
		b := strings.TrimSpace(*in.Body)
		if n := len([]rune(b)); n < 1 || n > 1000 {
			return nil, invalid("body must be 1-1000 characters")
		}
		body = &b
	}
	if in.Reaction != nil && !slices.Contains(storyReactions, *in.Reaction) {
		return nil, invalid("reaction must be love, fire, clap, laugh, wow or sad")
	}
	if body == nil && in.Reaction == nil {
		return nil, invalid("Send a reply or a reaction")
	}
	if err := s.take(ctx, p, ratelimit.Rule{Name: "message", Max: 30, Window: time.Minute}); err != nil {
		return nil, err
	}
	var out *model.StoryReplyMessage
	err := s.as(ctx, p, func(tx pgx.Tx) error {
		h, err := repository.GetStoryHead(ctx, tx, storyID)
		if err != nil {
			return err
		}
		if h.Deleted || h.Hidden || h.Suspended {
			return repository.ErrNotFound
		}
		if h.AuthorID == p.AccountID {
			return invalid("You can't reply to your own story")
		}
		blocked, err := repository.Blocked(ctx, tx, p.AccountID, h.AuthorID)
		if err != nil {
			return err
		}
		if blocked {
			return messagingUnavailable()
		}
		if h.Audience == "followers" {
			follows := false
			if h.DesignerID != nil {
				if follows, err = repository.Follows(ctx, tx, p.AccountID, *h.DesignerID); err != nil {
					return err
				}
			}
			if !follows {
				return repository.ErrNotFound
			}
		}
		if h.Expired {
			return newErr(http.StatusGone, "story_expired", "This story has expired")
		}
		msg, err := s.sendStoryReply(ctx, tx, p, h.AuthorID, storyID, body, in.Reaction)
		if err != nil {
			return err
		}
		out = msg
		return nil
	})
	if err != nil {
		return nil, err
	}
	return out, nil
}

// sendStoryReply delivers the message under the rules of D71 and D72 and
// tells the recipient unless it landed in their Requests folder.
func (s *Services) sendStoryReply(ctx context.Context, tx pgx.Tx, p *Principal, recipientID, storyID string, body, reaction *string) (*model.StoryReplyMessage, error) {
	if err := s.lockRequests(ctx, tx, p.AccountID, recipientID); err != nil {
		return nil, err
	}
	facts, err := repository.LoadSenderFacts(ctx, tx, p.AccountID, recipientID)
	if err != nil {
		return nil, err
	}
	if facts.Muted {
		return nil, errRequestPending() // a mute never shows: it answers as a request still waiting does
	}
	conv, err := repository.FindDirectConversation(ctx, tx, p.AccountID, recipientID)
	if err != nil {
		return nil, err
	}
	recipientActive := facts.RecipientFollowsSender
	switch {
	case conv != nil:
		if conv.SenderState != "active" {
			return nil, messagingUnavailable()
		}
		switch conv.RecipientState {
		case "active":
			recipientActive = true
		case "requested":
			if conv.SenderSent {
				return nil, errRequestPending()
			}
			recipientActive = false
		default:
			return nil, errRequestPending() // the recipient declined or hid it: the sender must not learn of it
		}
		if facts.SenderRestricted && !facts.RecipientFollowsSender {
			return nil, messagingUnavailable()
		}
	default:
		if facts.SenderRestricted {
			return nil, messagingUnavailable()
		}
		// A message to someone who does not follow the sender is a request; a
		// minor receives requests only from other minors (D72).
		if !facts.RecipientFollowsSender && !facts.RecipientAdult && facts.SenderAdult {
			return nil, messagingUnavailable()
		}
		state := conversationStateActive
		if !facts.RecipientFollowsSender {
			state = conversationStateRequest
		}
		if err := s.startLimits(ctx, tx, p.AccountID); err != nil {
			return nil, err
		}
		if err := s.requestRules(ctx, tx, p.AccountID, recipientID, state, !facts.RecipientFollowsSender); err != nil {
			return nil, err
		}
		id, err := repository.CreateDirectConversation(ctx, tx, p.AccountID, recipientID, !facts.RecipientFollowsSender)
		if errors.Is(err, repository.ErrConflict) {
			return nil, messagingUnavailable()
		}
		if err != nil {
			return nil, err
		}
		conv = &repository.DirectConversation{ID: id}
	}
	msg, err := repository.InsertStoryReply(ctx, tx, conv.ID, p.AccountID, storyID, body, reaction)
	if err != nil {
		return nil, err
	}
	sender, err := repository.AccountRefOf(ctx, tx, p.AccountID)
	if err != nil {
		return nil, err
	}
	msg.Sender = sender
	if recipientActive {
		text := p.Username + " replied to your story"
		if body == nil {
			text = p.Username + " reacted to your story"
		}
		if err := notify(ctx, tx, note{To: recipientID, Kind: "story_reply", PayloadRef: p.Username, RefKind: "account",
			Text: text, Actor: s.actor(ctx, tx, p)}); err != nil {
			return nil, err
		}
	}
	return msg, nil
}
