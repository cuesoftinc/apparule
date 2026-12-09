package repository

import (
	"context"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// PutReaction sets the account's one reaction on a message.
func PutReaction(ctx context.Context, tx pgx.Tx, conv, message, account, emoji string) error {
	_, err := tx.Exec(ctx, `INSERT INTO message_reaction (message_id, account_id, conversation_id, emoji)
		VALUES ($1::uuid, $2::uuid, $3::uuid, $4)
		ON CONFLICT (message_id, account_id) DO UPDATE SET emoji = EXCLUDED.emoji, created_at = now()`,
		message, account, conv, emoji)
	return translate(err)
}

// DropReaction removes the account's reaction on a message.
func DropReaction(ctx context.Context, tx pgx.Tx, message, account string) error {
	_, err := tx.Exec(ctx, `DELETE FROM message_reaction WHERE message_id = $1::uuid AND account_id = $2::uuid`, message, account)
	return translate(err)
}

// ReactionsOf counts the reactions on each message and finds the viewer's own.
func ReactionsOf(ctx context.Context, tx pgx.Tx, viewer string, messages []string) (map[string][]model.ReactionCount, map[string]string, error) {
	counts := map[string][]model.ReactionCount{}
	mine := map[string]string{}
	if len(messages) == 0 {
		return counts, mine, nil
	}
	rows, err := tx.Query(ctx, `SELECT message_id::text, emoji, count(*), bool_or(account_id = $2::uuid)
		FROM message_reaction WHERE message_id = ANY($1::uuid[]) GROUP BY message_id, emoji ORDER BY message_id, count(*) DESC, emoji`,
		messages, viewer)
	if err != nil {
		return nil, nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id, emoji string
		var n int
		var own bool
		if err := rows.Scan(&id, &emoji, &n, &own); err != nil {
			return nil, nil, err
		}
		counts[id] = append(counts[id], model.ReactionCount{Emoji: emoji, Count: n})
		if own {
			mine[id] = emoji
		}
	}
	return counts, mine, rows.Err()
}
