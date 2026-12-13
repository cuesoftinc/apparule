package repository

import (
	"context"

	"github.com/jackc/pgx/v5"
)

// Staff actions on chat reports (ruling C115, flows/trust-safety.md §1). They
// run as the system: staff are never members of the conversation.

// ChatMessageAny reads a message wherever it sits.
func ChatMessageAny(ctx context.Context, tx pgx.Tx, id string) (*ChatMessageRow, error) {
	m, err := scanChatMessage(tx.QueryRow(ctx, `SELECT `+chatMessageCols+` FROM message m LEFT JOIN media md ON md.id = m.media_id
		WHERE m.id::text = $1`, id))
	return m, translate(err)
}

// HeldMessageIDs are the message ids an unexpired evidence hold on the subject
// keeps: the only messages staff have read, so the only ones they may remove.
func HeldMessageIDs(ctx context.Context, tx pgx.Tx, kind, subjectID string) (map[string]bool, error) {
	rows, err := tx.Query(ctx, `SELECT DISTINCT l->>'id' FROM evidence_hold h, jsonb_array_elements(coalesce(h.messages, '[]'::jsonb)) l
		WHERE h.subject_kind = $1 AND h.subject_id = $2 AND h.held_until > now()`, kind, subjectID)
	if err != nil {
		return nil, err
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	out := make(map[string]bool, len(ids))
	for _, id := range ids {
		out[id] = true
	}
	return out, err
}

// ConversationKind is direct or group.
func ConversationKind(ctx context.Context, tx pgx.Tx, id string) (string, error) {
	var kind string
	err := tx.QueryRow(ctx, `SELECT kind FROM conversation WHERE id::text = $1`, id).Scan(&kind)
	return kind, translate(err)
}

// ConversationMemberID is the account, named by id or username, that is or
// was a member of the conversation; ErrNotFound when it never was.
func ConversationMemberID(ctx context.Context, tx pgx.Tx, conv, who string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT a.id::text FROM account a JOIN conversation_member m ON m.account_id = a.id AND m.conversation_id::text = $1
		WHERE a.id::text = $2 OR lower(a.username) = lower($2) LIMIT 1`, conv, who).Scan(&id)
	return id, translate(err)
}
