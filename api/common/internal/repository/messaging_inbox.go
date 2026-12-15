package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"
)

// The Inbox is a read-time union of conversations and order threads (D71):
// one keyset page of (kind, id, last activity), then one query per kind to
// fill the rows.

type InboxEntry struct {
	Kind string // direct | group | order
	ID   string
	At   time.Time
}

// InboxEntries pages the caller's Inbox newest first. folder primary also
// lists order threads; requests lists only the conversations waiting for an
// answer. A direct conversation the caller blocked the other side of is gone
// for the caller, and one with no message yet is not listed.
func InboxEntries(ctx context.Context, tx pgx.Tx, me, folder string, cursor *time.Time, cursorID string, limit int) ([]InboxEntry, error) {
	sql, args := inboxEntriesSQL(me, folder, cursor, cursorID, limit)
	rows, err := tx.Query(ctx, sql, args...)
	if err != nil {
		return nil, err
	}
	return scanInboxEntries(rows)
}

// QueueInboxEntries queues InboxEntries.
func QueueInboxEntries(b *pgx.Batch, out *[]InboxEntry, me, folder string, cursor *time.Time, cursorID string, limit int) {
	sql, args := inboxEntriesSQL(me, folder, cursor, cursorID, limit)
	b.Queue(sql, args...).Query(func(rows pgx.Rows) (err error) {
		*out, err = scanInboxEntries(rows)
		return err
	})
}

func scanInboxEntries(rows pgx.Rows) ([]InboxEntry, error) {
	return collect(rows, func(r pgx.Row) (*InboxEntry, error) {
		var e InboxEntry
		return &e, r.Scan(&e.Kind, &e.ID, &e.At)
	})
}

func inboxEntriesSQL(me, folder string, cursor *time.Time, cursorID string, limit int) (string, []any) {
	state := "active"
	if folder == "requests" {
		state = "requested"
	}
	orders := ""
	if folder != "requests" {
		orders = `UNION ALL
		SELECT 'order', r.id::text, greatest(r.created_at,
				coalesce((SELECT max(tm.created_at) FROM thread_message tm WHERE tm.request_id = r.id), r.created_at),
				coalesce((SELECT max(oe.created_at) FROM order_event oe WHERE oe.request_id = r.id), r.created_at))
		FROM request r`
	}
	return `SELECT kind, id, at FROM (
		SELECT c.kind, c.id::text AS id, coalesce(c.last_message_at, c.created_at) AS at
		FROM conversation_member m JOIN conversation c ON c.id = m.conversation_id
		WHERE m.account_id = $1::uuid AND m.state = $2
			AND (c.kind = 'group' OR c.last_message_id IS NOT NULL)
			AND NOT (c.kind = 'direct' AND EXISTS (
				SELECT 1 FROM conversation_member o JOIN block b ON b.blocker_id = $1::uuid AND b.blocked_id = o.account_id
				WHERE o.conversation_id = c.id AND o.account_id <> $1::uuid))
		` + orders + `
	) t WHERE ($3::timestamptz IS NULL OR (at, id) < ($3, $4))
	ORDER BY at DESC, id DESC LIMIT $5`, []any{me, state, cursor, cursorID, limit}
}

// InboxConv is a conversation row of the Inbox with its last message and the
// caller's unread count.
type InboxConv struct {
	ID           string
	Kind         string
	Title        *string
	MutedUntil   *time.Time
	LastID       *string
	LastKind     *string
	LastBody     *string
	LastSender   *string
	LastReaction *string
	LastAt       *time.Time
	LastDeleted  bool
	Unread       int
}

func InboxConversations(ctx context.Context, tx pgx.Tx, me string, ids []string) ([]InboxConv, error) {
	rows, err := tx.Query(ctx, inboxConversationsSQL, me, ids)
	if err != nil {
		return nil, err
	}
	return scanInboxConversations(rows)
}

const inboxConversationsSQL = `SELECT c.id::text, c.kind, c.title, m.muted_until,
			lm.id::text, lm.kind, lm.body, lm.sender_id::text, lm.reaction, lm.created_at, coalesce(lm.deleted_at IS NOT NULL, false),
			(SELECT count(*) FROM message x WHERE x.conversation_id = c.id AND x.deleted_at IS NULL AND x.kind <> 'system'
				AND x.sender_id IS DISTINCT FROM $1::uuid AND x.created_at >= m.joined_at
				AND (m.last_read_message_id IS NULL OR (x.created_at, x.id) > (
					SELECT lr.created_at, lr.id FROM message lr WHERE lr.id = m.last_read_message_id)))
		FROM conversation c JOIN conversation_member m ON m.conversation_id = c.id AND m.account_id = $1::uuid
		LEFT JOIN message lm ON lm.id = c.last_message_id
		WHERE c.id = ANY($2::uuid[])`

func scanInboxConversations(rows pgx.Rows) ([]InboxConv, error) {
	return collect(rows, func(r pgx.Row) (*InboxConv, error) {
		var c InboxConv
		return &c, r.Scan(&c.ID, &c.Kind, &c.Title, &c.MutedUntil, &c.LastID, &c.LastKind, &c.LastBody, &c.LastSender,
			&c.LastReaction, &c.LastAt, &c.LastDeleted, &c.Unread)
	})
}

// OthersIn lists the members of each conversation other than the caller who
// are still in it, for a row's title and faces, and the ones who declined a
// request the caller made: to its sender a decline reads as a request waiting.
func OthersIn(ctx context.Context, tx pgx.Tx, me string, convs []string) (map[string][]Peer, error) {
	rows, err := tx.Query(ctx, othersInSQL, me, convs)
	if err != nil {
		return nil, err
	}
	return scanOthersIn(rows)
}

const othersInSQL = `SELECT m.conversation_id::text, ` + peerCols + ` FROM conversation_member m
		JOIN account a ON a.id = m.account_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE m.conversation_id = ANY($2::uuid[]) AND m.account_id <> $1::uuid
			AND (m.state IN ('active', 'requested') OR (m.state = 'left' AND m.declined_at IS NOT NULL AND m.added_by = $1::uuid))
		ORDER BY m.joined_at, a.username, a.id`

func scanOthersIn(rows pgx.Rows) (map[string][]Peer, error) {
	defer rows.Close()
	out := map[string][]Peer{}
	for rows.Next() {
		var conv string
		var p Peer
		if err := rows.Scan(&conv, &p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified, &p.AgeBand,
			&p.Unavailable, &p.RestrictedTill, &p.DesignerID); err != nil {
			return nil, err
		}
		out[conv] = append(out[conv], p)
	}
	return out, rows.Err()
}

// InboxOrder is an order thread row: the order card, the other party and the
// last thread message.
type InboxOrder struct {
	RequestID   string
	OrderNumber string
	ThumbKey    string
	Status      string
	QuoteMinor  *int64
	BudgetMinor *int64
	Currency    string
	OtherID     string
	LastBody    *string
	LastAuthor  *string
	LastAt      *time.Time
	At          time.Time
	Unread      int
}

func InboxOrders(ctx context.Context, tx pgx.Tx, me string, ids []string) ([]InboxOrder, error) {
	rows, err := tx.Query(ctx, inboxOrdersSQL, me, ids)
	if err != nil {
		return nil, err
	}
	return scanInboxOrders(rows)
}

const inboxOrdersSQL = `SELECT r.id::text, r.order_number, r.post_thumb_key, r.status, r.quote_cents, r.budget_cents, r.currency::text,
			CASE WHEN r.customer_account_id = $1::uuid THEN r.designer_account_id ELSE r.customer_account_id END::text,
			lm.body, CASE WHEN lm.author_is_staff THEN 'support' ELSE lm.author_account_id::text END, lm.created_at,
			greatest(r.created_at, coalesce(lm.created_at, r.created_at),
				coalesce((SELECT max(oe.created_at) FROM order_event oe WHERE oe.request_id = r.id), r.created_at)),
			(SELECT count(*) FROM notification n WHERE n.account_id = $1::uuid AND n.read_at IS NULL
				AND n.payload_ref = r.id::text AND n.kind IN ('quote', 'status_change'))
		FROM request r LEFT JOIN LATERAL (SELECT tm.body, tm.author_account_id, tm.author_is_staff, tm.created_at FROM thread_message tm
			WHERE tm.request_id = r.id ORDER BY tm.created_at DESC, tm.id DESC LIMIT 1) lm ON true
		WHERE r.id = ANY($2::uuid[])`

func scanInboxOrders(rows pgx.Rows) ([]InboxOrder, error) {
	return collect(rows, func(r pgx.Row) (*InboxOrder, error) {
		var o InboxOrder
		return &o, r.Scan(&o.RequestID, &o.OrderNumber, &o.ThumbKey, &o.Status, &o.QuoteMinor, &o.BudgetMinor, &o.Currency,
			&o.OtherID, &o.LastBody, &o.LastAuthor, &o.LastAt, &o.At, &o.Unread)
	})
}

// RecipientRows are people the caller may be offered in New Message: followed
// accounts when q is empty, a name search otherwise; blocked either way,
// suspended and the caller are left out. The age rules (D72) apply after.
func RecipientRows(ctx context.Context, tx pgx.Tx, me, q string, offset, limit int) ([]Peer, error) {
	var rows pgx.Rows
	var err error
	if q == "" {
		rows, err = tx.Query(ctx, `SELECT `+peerCols+` FROM follow f JOIN designer_profile d ON d.id = f.designer_id
			JOIN account a ON a.id = d.account_id
			WHERE f.follower_id = $1::uuid AND a.id <> $1::uuid AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'
				AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = $1::uuid AND b.blocked_id = a.id) OR (b.blocker_id = a.id AND b.blocked_id = $1::uuid))
			ORDER BY f.created_at DESC, a.id OFFSET $2 LIMIT $3`, me, offset, limit)
	} else {
		rows, err = tx.Query(ctx, `SELECT `+peerCols+` FROM account a LEFT JOIN designer_profile d ON d.account_id = a.id
			WHERE a.id <> $1::uuid AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND a.deletion_state = 'active'
				AND (a.username ILIKE $4 OR a.display_name ILIKE $4 OR d.display_name ILIKE $4)
				AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = $1::uuid AND b.blocked_id = a.id) OR (b.blocker_id = a.id AND b.blocked_id = $1::uuid))
			ORDER BY a.username, a.id OFFSET $2 LIMIT $3`, me, offset, limit, "%"+escapeLike(q)+"%")
	}
	if err != nil {
		return nil, err
	}
	return collect(rows, scanPeer)
}

// unreadSQL is true for a conversation member row m of conversation c that
// holds a message from someone else the member has not read.
const unreadSQL = `EXISTS (SELECT 1 FROM message x WHERE x.conversation_id = c.id AND x.deleted_at IS NULL AND x.kind <> 'system'
	AND x.sender_id IS DISTINCT FROM $1::uuid AND x.created_at >= m.joined_at
	AND (m.last_read_message_id IS NULL OR (x.created_at, x.id) > (
		SELECT lr.created_at, lr.id FROM message lr WHERE lr.id = m.last_read_message_id)))`

const visibleConversationSQL = `(c.kind = 'group' OR c.last_message_id IS NOT NULL)
	AND NOT (c.kind = 'direct' AND EXISTS (
		SELECT 1 FROM conversation_member o JOIN block b ON b.blocker_id = $1::uuid AND b.blocked_id = o.account_id
		WHERE o.conversation_id = c.id AND o.account_id <> $1::uuid))`

// UnreadFolders counts the rows with something unread: primary adds the order
// threads whose notifications are unread (they dot the Messages tab).
func UnreadFolders(ctx context.Context, tx pgx.Tx, me string) (primary, requests int, err error) {
	err = tx.QueryRow(ctx, `SELECT
		(SELECT count(*) FROM conversation_member m JOIN conversation c ON c.id = m.conversation_id
			WHERE m.account_id = $1::uuid AND m.state = 'active' AND `+visibleConversationSQL+` AND `+unreadSQL+`)
		+ (SELECT count(*) FROM request r WHERE EXISTS (SELECT 1 FROM notification n WHERE n.account_id = $1::uuid
			AND n.read_at IS NULL AND n.payload_ref = r.id::text AND n.kind IN ('quote', 'status_change'))),
		(SELECT count(*) FROM conversation_member m JOIN conversation c ON c.id = m.conversation_id
			WHERE m.account_id = $1::uuid AND m.state = 'requested' AND `+visibleConversationSQL+` AND `+unreadSQL+`)`, me).Scan(&primary, &requests)
	return primary, requests, err
}

// ReadConversationNotifications marks the caller's message notifications for a conversation read.
func ReadConversationNotifications(ctx context.Context, tx pgx.Tx, me, conv string) error {
	_, err := tx.Exec(ctx, `UPDATE notification SET read_at = now() WHERE account_id = $1::uuid AND read_at IS NULL
		AND payload_ref = $2 AND kind IN ('message', 'message_request')`, me, conv)
	return err
}

// AttachmentsReservedSince counts the upload batches an account reserved for conversations in a window.
func AttachmentsReservedSince(ctx context.Context, tx pgx.Tx, me string, window time.Duration) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM conversation_attachment WHERE account_id = $1::uuid AND created_at > now() - make_interval(secs => $2)`,
		me, window.Seconds()).Scan(&n)
	return n, err
}

// QueueInboxRows queues the reads that fill a page of Inbox entries: the conversations and their other members, the
// order threads and the other party of each, all keyed by the entries' ids (the order parties by the requests
// themselves, where PeersByID waited for InboxOrders' answer).
func QueueInboxRows(b *pgx.Batch, me string, convIDs, orderIDs []string,
	convs *[]InboxConv, others *map[string][]Peer, orders *[]InboxOrder, peers *map[string]Peer) {
	*others, *peers = map[string][]Peer{}, map[string]Peer{}
	if len(convIDs) > 0 {
		b.Queue(inboxConversationsSQL, me, convIDs).Query(func(rows pgx.Rows) (err error) {
			*convs, err = scanInboxConversations(rows)
			return err
		})
		b.Queue(othersInSQL, me, convIDs).Query(func(rows pgx.Rows) (err error) {
			*others, err = scanOthersIn(rows)
			return err
		})
	}
	if len(orderIDs) > 0 {
		b.Queue(inboxOrdersSQL, me, orderIDs).Query(func(rows pgx.Rows) (err error) {
			*orders, err = scanInboxOrders(rows)
			return err
		})
		b.Queue(`SELECT `+peerCols+` FROM account a LEFT JOIN designer_profile d ON d.account_id = a.id
			WHERE a.id IN (SELECT CASE WHEN r.customer_account_id = $1::uuid THEN r.designer_account_id ELSE r.customer_account_id END
				FROM request r WHERE r.id = ANY($2::uuid[]))`, me, orderIDs).Query(func(rows pgx.Rows) error {
			list, err := collect(rows, scanPeer)
			for _, p := range list {
				(*peers)[p.ID] = p
			}
			return err
		})
	}
}
