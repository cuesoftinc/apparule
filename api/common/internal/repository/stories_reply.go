package repository

import (
	"context"
	"sort"
	"strings"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// DirectKey is a direct conversation's unique key: the two account ids,
// lower case, sorted and joined with a colon.
func DirectKey(a, b string) string {
	ids := []string{strings.ToLower(a), strings.ToLower(b)}
	sort.Strings(ids)
	return ids[0] + ":" + ids[1]
}

// SenderFacts is what a send between two accounts depends on.
type SenderFacts struct {
	RecipientFollowsSender bool
	SenderRestricted       bool
	SenderAdult            bool
	RecipientAdult         bool
	Muted                  bool
}

// LoadSenderFacts reads the facts of a first or later message from sender to
// recipient. The mute row belongs to the recipient, so it is read under the
// bypass: the sender never learns of it.
func LoadSenderFacts(ctx context.Context, tx pgx.Tx, senderID, recipientID string) (*SenderFacts, error) {
	var f SenderFacts
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT
				EXISTS (SELECT 1 FROM follow fo JOIN designer_profile d ON d.id = fo.designer_id
					WHERE fo.follower_id = $2 AND d.account_id = $1),
				coalesce((SELECT messaging_restricted_until > now() FROM account WHERE id = $1), false),
				coalesce((SELECT age_band = '18_plus' FROM account WHERE id = $1), false),
				coalesce((SELECT age_band = '18_plus' FROM account WHERE id = $2), false),
				EXISTS (SELECT 1 FROM message_mute mm WHERE mm.account_id = $2 AND mm.muted_id = $1 AND mm.until > now())`,
			senderID, recipientID).
			Scan(&f.RecipientFollowsSender, &f.SenderRestricted, &f.SenderAdult, &f.RecipientAdult, &f.Muted)
	})
	return &f, err
}

// DirectConversation is an existing direct conversation as the sender sees it.
type DirectConversation struct {
	ID             string
	SenderState    string
	RecipientState string
	SenderSent     bool
}

// FindDirectConversation returns the direct conversation of the pair, or nil.
func FindDirectConversation(ctx context.Context, tx pgx.Tx, senderID, recipientID string) (*DirectConversation, error) {
	var c DirectConversation
	err := Bypass(ctx, tx, func() error {
		err := tx.QueryRow(ctx, `SELECT c.id,
				coalesce((SELECT state FROM conversation_member WHERE conversation_id = c.id AND account_id = $2), ''),
				coalesce((SELECT state FROM conversation_member WHERE conversation_id = c.id AND account_id = $3), ''),
				EXISTS (SELECT 1 FROM message m WHERE m.conversation_id = c.id AND m.sender_id = $2)
			FROM conversation c WHERE c.direct_key = $1`, DirectKey(senderID, recipientID), senderID, recipientID).
			Scan(&c.ID, &c.SenderState, &c.RecipientState, &c.SenderSent)
		if err == pgx.ErrNoRows {
			c.ID = ""
			return nil
		}
		return err
	})
	if err != nil || c.ID == "" {
		return nil, err
	}
	return &c, nil
}

// CreateDirectConversation opens the pair's conversation; the recipient's
// side is their Requests folder when requested.
func CreateDirectConversation(ctx context.Context, tx pgx.Tx, senderID, recipientID string, requested bool) (string, error) {
	var id string
	var err error
	state := "active"
	if requested {
		state = "requested"
	}
	if err := tx.QueryRow(ctx, `INSERT INTO conversation (kind, created_by, direct_key) VALUES ('direct', $1, $2) RETURNING id`,
		senderID, DirectKey(senderID, recipientID)).Scan(&id); err != nil {
		return "", translate(err)
	}
	if _, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id, role, state, added_by)
		VALUES ($1, $2, 'owner', 'active', $2)`, id, senderID); err != nil {
		return "", err
	}
	// A follower's row is written Active with the policy lifted (the caller checked the
	// follow); a stranger's is a request, which the policy lets the sender write.
	write := func() error {
		_, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id, role, state, added_by, request_started_at)
			VALUES ($1, $2, 'member', $3, $4, CASE WHEN $3 = 'requested' THEN now() END)`, id, recipientID, state, senderID)
		return err
	}
	if requested {
		err = write()
	} else {
		err = Bypass(ctx, tx, write)
	}
	if err != nil {
		return "", err
	}
	return id, nil
}

// InsertStoryReply writes the story_reply message and moves the
// conversation's last message and the sender's read marker to it.
func InsertStoryReply(ctx context.Context, tx pgx.Tx, conversationID, senderID, storyID string, body, reaction *string) (*model.StoryReplyMessage, error) {
	var m model.StoryReplyMessage
	var ref string
	err := tx.QueryRow(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body, reaction, shared_ref)
		VALUES ($1, $2, 'story_reply', $3, $4, jsonb_build_object('type', 'story', 'id', $5::text))
		RETURNING id, conversation_id, kind, body, reaction, created_at, shared_ref->>'id'`,
		conversationID, senderID, body, reaction, storyID).Scan(&m.ID, &m.ConversationID, &m.Kind, &m.Body, &m.Reaction, &m.CreatedAt, &ref)
	if err != nil {
		return nil, err
	}
	available := true
	m.SharedRef = &model.StorySharedRef{Type: "story", ID: ref, Available: &available}
	if _, err := tx.Exec(ctx, `UPDATE conversation SET last_message_id = $2, last_message_at = $3 WHERE id = $1`, conversationID, m.ID, m.CreatedAt); err != nil {
		return nil, err
	}
	_, err = tx.Exec(ctx, `UPDATE conversation_member SET last_read_message_id = $3 WHERE conversation_id = $1 AND account_id = $2`,
		conversationID, senderID, m.ID)
	return &m, err
}

// AccountRefOf reads an account's AccountRef.
func AccountRefOf(ctx context.Context, tx pgx.Tx, id string) (*model.AccountRef, error) {
	var ref model.AccountRef
	err := tx.QueryRow(ctx, `SELECT `+accountRefCols+` FROM account a LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE a.id = $1`, id).Scan(&ref.ID, &ref.Username, &ref.DisplayName, &ref.AvatarURL, &ref.IsDesigner, &ref.Verified)
	return &ref, translate(err)
}
