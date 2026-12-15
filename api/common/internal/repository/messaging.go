package repository

import (
	"context"
	"encoding/json"
	"errors"
	"sort"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// Messaging reads and writes (data-model.md §7.3, D71). Every statement runs
// as the caller, so row-level security keeps a conversation and its messages
// to its members; the few facts about other accounts (age band, blocks,
// follows) are public columns.

// ── People ──────────────────────────────────────────────────────────────

// Peer is what the messaging rules need to know about an account.
type Peer struct {
	model.AccountRef
	// AgeBand is "13_17", "18_plus" or "" for an account that has not answered.
	AgeBand        string
	Unavailable    bool // suspended or on its way out
	RestrictedTill *time.Time
	DesignerID     *string
}

// Minor reports whether the 13 to 17 protections apply to the account: a
// declared minor and one that has not answered (D72).
func (p Peer) Minor() bool { return p.AgeBand != "18_plus" }

// Teen reports an account that answered 13 to 17: only it may find another
// minor by name (D72); one that has not answered may not.
func (p Peer) Teen() bool { return p.AgeBand == "13_17" }

func (p Peer) Restricted(now time.Time) bool {
	return p.RestrictedTill != nil && p.RestrictedTill.After(now)
}

const peerCols = `a.id::text, a.username, coalesce(nullif(d.display_name, ''), nullif(a.display_name, ''), a.username), a.avatar_url,
	(d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false), coalesce(a.age_band, ''),
	a.suspended_at IS NOT NULL OR a.parent_held IS TRUE OR a.deletion_state <> 'active', a.messaging_restricted_until, d.id::text`

func scanPeer(r pgx.Row) (*Peer, error) {
	var p Peer
	err := r.Scan(&p.ID, &p.Username, &p.DisplayName, &p.AvatarURL, &p.IsDesigner, &p.Verified, &p.AgeBand,
		&p.Unavailable, &p.RestrictedTill, &p.DesignerID)
	return &p, err
}

// PeersByID reads accounts by id; an unknown id is simply absent.
func PeersByID(ctx context.Context, tx pgx.Tx, ids []string) (map[string]Peer, error) {
	rows, err := tx.Query(ctx, `SELECT `+peerCols+` FROM account a LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE a.id = ANY($1::uuid[])`, ids)
	if err != nil {
		return nil, err
	}
	list, err := collect(rows, scanPeer)
	out := make(map[string]Peer, len(list))
	for _, p := range list {
		out[p.ID] = p
	}
	return out, err
}

// FollowersAmong reports which of accounts follow target.
func FollowersAmong(ctx context.Context, tx pgx.Tx, accounts []string, target string) (map[string]bool, error) {
	return idSet(ctx, tx, `SELECT f.follower_id::text FROM follow f JOIN designer_profile d ON d.id = f.designer_id
		WHERE d.account_id = $2::uuid AND f.follower_id = ANY($1::uuid[])`, accounts, target)
}

// FollowedAmong reports which of targets the viewer follows.
func FollowedAmong(ctx context.Context, tx pgx.Tx, viewer string, targets []string) (map[string]bool, error) {
	return idSet(ctx, tx, `SELECT d.account_id::text FROM follow f JOIN designer_profile d ON d.id = f.designer_id
		WHERE f.follower_id = $2::uuid AND d.account_id = ANY($1::uuid[])`, targets, viewer)
}

// OrderPartners reports which of others share an order with the caller; the
// request table's own policy shows the caller only their orders.
func OrderPartners(ctx context.Context, tx pgx.Tx, me string, others []string) (map[string]bool, error) {
	return idSet(ctx, tx, `SELECT CASE WHEN customer_account_id = $2::uuid THEN designer_account_id ELSE customer_account_id END::text
		FROM request WHERE (customer_account_id = $2::uuid AND designer_account_id = ANY($1::uuid[]))
			OR (designer_account_id = $2::uuid AND customer_account_id = ANY($1::uuid[]))`, others, me)
}

// BlockedAmong reports which of others are blocked with the caller either way.
func BlockedAmong(ctx context.Context, tx pgx.Tx, me string, others []string) (map[string]bool, error) {
	return idSet(ctx, tx, `SELECT CASE WHEN blocker_id = $2::uuid THEN blocked_id ELSE blocker_id END::text FROM block
		WHERE (blocker_id = $2::uuid AND blocked_id = ANY($1::uuid[])) OR (blocked_id = $2::uuid AND blocker_id = ANY($1::uuid[]))`, others, me)
}

// IBlocked reports a block the caller made.
func IBlocked(ctx context.Context, tx pgx.Tx, me, other string) (bool, error) {
	var on bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM block WHERE blocker_id = $1::uuid AND blocked_id = $2::uuid)`, me, other).Scan(&on)
	return on, err
}

func idSet(ctx context.Context, tx pgx.Tx, sql string, list []string, one string) (map[string]bool, error) {
	out := map[string]bool{}
	if len(list) == 0 {
		return out, nil
	}
	rows, err := tx.Query(ctx, sql, list, one)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out[id] = true
	}
	return out, rows.Err()
}

// ── Conversations ───────────────────────────────────────────────────────

// ConvRow is a conversation with the caller's own membership.
type ConvRow struct {
	ID            string
	Kind          string
	Title         *string
	CreatedBy     *string
	LastMessageID *string
	LastMessageAt *time.Time
	CreatedAt     time.Time
	MyRole        string
	MyState       string
	MyMutedUntil  *time.Time
	MyJoinedAt    time.Time
	MyLeftAt      *time.Time
	MyLastRead    *string
}

const convCols = `c.id::text, c.kind, c.title, c.created_by::text, c.last_message_id::text, c.last_message_at, c.created_at,
	m.role, m.state, m.muted_until, m.joined_at, m.left_at, m.last_read_message_id::text`

func scanConv(r pgx.Row) (*ConvRow, error) {
	var c ConvRow
	err := r.Scan(&c.ID, &c.Kind, &c.Title, &c.CreatedBy, &c.LastMessageID, &c.LastMessageAt, &c.CreatedAt,
		&c.MyRole, &c.MyState, &c.MyMutedUntil, &c.MyJoinedAt, &c.MyLeftAt, &c.MyLastRead)
	return &c, err
}

// ConversationOf reads a conversation the caller is a member of in any state;
// anyone else gets ErrNotFound.
func ConversationOf(ctx context.Context, tx pgx.Tx, id, me string) (*ConvRow, error) {
	c, err := scanConv(tx.QueryRow(ctx, `SELECT `+convCols+` FROM conversation c
		JOIN conversation_member m ON m.conversation_id = c.id AND m.account_id = $2::uuid WHERE c.id = $1::uuid`, id, me))
	return c, translate(err)
}

// DirectOf finds the direct conversation of a pair, as seen by me.
func DirectOf(ctx context.Context, tx pgx.Tx, key, me string) (*ConvRow, error) {
	c, err := scanConv(tx.QueryRow(ctx, `SELECT `+convCols+` FROM conversation c
		JOIN conversation_member m ON m.conversation_id = c.id AND m.account_id = $2::uuid WHERE c.direct_key = $1`, key, me))
	return c, translate(err)
}

func NewConversation(ctx context.Context, tx pgx.Tx, kind string, title *string, createdBy string, directKey *string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO conversation (kind, title, created_by, direct_key) VALUES ($1, $2, $3::uuid, $4) RETURNING id::text`,
		kind, title, createdBy, directKey).Scan(&id)
	return id, translate(err)
}

// PutMember adds an account to a conversation or brings a former member back,
// joined now: a returning member sees nothing from before. addedBy is who put
// them in, and the first one stays whoever brings them back; request_started_at
// keeps the first time they were put in Requests, so removing and re-adding
// someone does not start a fresh request.
func PutMember(ctx context.Context, tx pgx.Tx, conv, account, role, state, addedBy string) error {
	_, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id, role, state, added_by, request_started_at)
		VALUES ($1::uuid, $2::uuid, $3, $4, $5::uuid, CASE WHEN $4 = 'requested' THEN now() END)
		ON CONFLICT (conversation_id, account_id) DO UPDATE
		SET state = EXCLUDED.state, role = EXCLUDED.role, joined_at = now(), left_at = NULL, last_read_message_id = NULL,
			declined_at = NULL, added_by = coalesce(conversation_member.added_by, EXCLUDED.added_by),
			request_started_at = coalesce(conversation_member.request_started_at, EXCLUDED.request_started_at)`,
		conv, account, role, state, nullIfEmpty(addedBy))
	return err
}

// SetMemberState changes a state without touching what the member saw.
func SetMemberState(ctx context.Context, tx pgx.Tx, conv, account, state string) error {
	_, err := tx.Exec(ctx, `UPDATE conversation_member SET state = $3,
			left_at = CASE WHEN $3 IN ('left', 'removed') THEN now() ELSE NULL END,
			declined_at = CASE WHEN $3 = 'left' THEN declined_at END
		WHERE conversation_id = $1::uuid AND account_id = $2::uuid`, conv, account, state)
	return err
}

// MoveMember changes a state only while the row is still in one of the states
// the caller read, and says whether it was: the update re-reads the row after
// waiting for a concurrent writer, so a transition lost to another request
// changes nothing instead of tripping the member guard.
func MoveMember(ctx context.Context, tx pgx.Tx, conv, account string, from []string, to string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE conversation_member SET state = $4,
			left_at = CASE WHEN $4 IN ('left', 'removed') THEN now() ELSE NULL END
		WHERE conversation_id = $1::uuid AND account_id = $2::uuid AND state = ANY($3::text[])`, conv, account, from, to)
	return tag.RowsAffected() == 1, err
}

// DeclineMember is a member leaving a request: the row is hidden from them, and
// kept as a declined request for the account that put them there.
func DeclineMember(ctx context.Context, tx pgx.Tx, conv, account string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE conversation_member SET state = 'left', left_at = now(), declined_at = now()
		WHERE conversation_id = $1::uuid AND account_id = $2::uuid AND state = 'requested'`, conv, account)
	return tag.RowsAffected() == 1, err
}

// LockMembers holds every member row of a conversation, in a fixed order, until
// the transaction ends, so what is read next is read after the last writer.
func LockMembers(ctx context.Context, tx pgx.Tx, conv string) error {
	return Bypass(ctx, tx, func() error {
		_, err := tx.Exec(ctx, `SELECT account_id FROM conversation_member WHERE conversation_id = $1::uuid ORDER BY account_id FOR UPDATE`, conv)
		return err
	})
}

func SetMemberRole(ctx context.Context, tx pgx.Tx, conv, account, role string) error {
	_, err := tx.Exec(ctx, `UPDATE conversation_member SET role = $3 WHERE conversation_id = $1::uuid AND account_id = $2::uuid`, conv, account, role)
	return err
}

func SetConversationTitle(ctx context.Context, tx pgx.Tx, conv string, title string) error {
	_, err := tx.Exec(ctx, `UPDATE conversation SET title = $2 WHERE id = $1::uuid AND kind = 'group'`, conv, title)
	return err
}

func SetMemberMute(ctx context.Context, tx pgx.Tx, conv, account string, until *time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE conversation_member SET muted_until = $3 WHERE conversation_id = $1::uuid AND account_id = $2::uuid`, conv, account, until)
	return err
}

type MemberRow struct {
	AccountID        string
	Role             string
	State            string
	JoinedAt         time.Time
	MutedUntil       *time.Time
	AddedBy          *string
	RequestStartedAt *time.Time
	LeftAt           *time.Time
	DeclinedAt       *time.Time
}

// RequestSince is when the member's first request in this conversation began.
func (m MemberRow) RequestSince() time.Time {
	if m.RequestStartedAt != nil {
		return *m.RequestStartedAt
	}
	return m.JoinedAt
}

// MembersOf lists every member row in joined order.
func MembersOf(ctx context.Context, tx pgx.Tx, conv string) ([]MemberRow, error) {
	rows, err := tx.Query(ctx, `SELECT account_id::text, role, state, joined_at, muted_until, added_by::text, request_started_at, left_at, declined_at FROM conversation_member
		WHERE conversation_id = $1::uuid ORDER BY joined_at, account_id`, conv)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*MemberRow, error) {
		var m MemberRow
		return &m, r.Scan(&m.AccountID, &m.Role, &m.State, &m.JoinedAt, &m.MutedUntil, &m.AddedBy, &m.RequestStartedAt, &m.LeftAt, &m.DeclinedAt)
	})
}

// ── Declined requests ───────────────────────────────────────────────────

// MuteOf reads the mute `account` put on `muted`: when it began and ends.
func MuteOf(ctx context.Context, tx pgx.Tx, account, muted string) (created, until time.Time, found bool, err error) {
	err = tx.QueryRow(ctx, `SELECT created_at, until FROM message_mute WHERE account_id = $1::uuid AND muted_id = $2::uuid`, account, muted).
		Scan(&created, &until)
	if errors.Is(err, pgx.ErrNoRows) {
		return created, until, false, nil
	}
	return created, until, err == nil, err
}

func PutMute(ctx context.Context, tx pgx.Tx, account, muted string, until time.Time) error {
	_, err := tx.Exec(ctx, `INSERT INTO message_mute (account_id, muted_id, until) VALUES ($1::uuid, $2::uuid, $3)
		ON CONFLICT (account_id, muted_id) DO UPDATE SET until = EXCLUDED.until, created_at = now()`, account, muted, until)
	return err
}

func DropMute(ctx context.Context, tx pgx.Tx, account, muted string) error {
	_, err := tx.Exec(ctx, `DELETE FROM message_mute WHERE account_id = $1::uuid AND muted_id = $2::uuid`, account, muted)
	return err
}

// ── Messages ────────────────────────────────────────────────────────────

type ChatMessageRow struct {
	ID             string
	ConversationID string
	SenderID       *string
	Kind           string
	Body           *string
	MediaID        *string
	MediaKey       *string
	SharedRef      *model.SharedRef
	ReplyToID      *string
	Reaction       *string
	ClientKey      *string
	CreatedAt      time.Time
	DeletedAt      *time.Time
	// AttachIDs and AttachKeys are every photo of the message in order.
	AttachIDs  []string
	AttachKeys []string
}

const chatMessageCols = `m.id::text, m.conversation_id::text, m.sender_id::text, m.kind, m.body, m.media_id::text, md.object_key,
	m.shared_ref, m.reply_to_id::text, m.reaction, m.client_key, m.created_at, m.deleted_at,
	(SELECT array_agg(a.media_id::text ORDER BY a.position) FROM message_attachment a WHERE a.message_id = m.id),
	(SELECT array_agg(am.object_key ORDER BY a.position) FROM message_attachment a JOIN media am ON am.id = a.media_id WHERE a.message_id = m.id)`

func scanChatMessage(r pgx.Row) (*ChatMessageRow, error) {
	var m ChatMessageRow
	var ref []byte
	if err := r.Scan(&m.ID, &m.ConversationID, &m.SenderID, &m.Kind, &m.Body, &m.MediaID, &m.MediaKey, &ref,
		&m.ReplyToID, &m.Reaction, &m.ClientKey, &m.CreatedAt, &m.DeletedAt, &m.AttachIDs, &m.AttachKeys); err != nil {
		return nil, err
	}
	if len(ref) > 0 {
		m.SharedRef = &model.SharedRef{}
		if err := json.Unmarshal(ref, m.SharedRef); err != nil {
			return nil, err
		}
	}
	return &m, nil
}

type NewMessage struct {
	ConversationID string
	SenderID       *string
	Kind           string
	Body           *string
	MediaID        *string
	MediaIDs       []string
	SharedRef      *model.SharedRef
	ReplyToID      *string
	Reaction       *string
	ClientKey      *string
}

// AddMessage stores a message and makes it the conversation's last.
func AddMessage(ctx context.Context, tx pgx.Tx, in NewMessage) (*ChatMessageRow, error) {
	var ref any
	if in.SharedRef != nil {
		ref = mustJSON(map[string]string{"type": in.SharedRef.Type, "id": in.SharedRef.ID})
	}
	var id string
	var at time.Time
	err := tx.QueryRow(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body, media_id, shared_ref, reply_to_id, reaction, client_key)
		VALUES ($1::uuid, $2::uuid, $3, $4, $5::uuid, $6::jsonb, $7::uuid, $8, $9) RETURNING id::text, created_at`,
		in.ConversationID, in.SenderID, in.Kind, in.Body, in.MediaID, ref, in.ReplyToID, in.Reaction, in.ClientKey).Scan(&id, &at)
	if err != nil {
		return nil, translate(err)
	}
	for i, media := range in.MediaIDs {
		if _, err := tx.Exec(ctx, `INSERT INTO message_attachment (message_id, media_id, position) VALUES ($1::uuid, $2::uuid, $3)`,
			id, media, i); err != nil {
			return nil, translate(err)
		}
	}
	if _, err := tx.Exec(ctx, `UPDATE conversation SET last_message_id = $2::uuid, last_message_at = $3 WHERE id = $1::uuid`,
		in.ConversationID, id, at); err != nil {
		return nil, err
	}
	return ChatMessageByID(ctx, tx, in.ConversationID, id)
}

func ChatMessageByID(ctx context.Context, tx pgx.Tx, conv, id string) (*ChatMessageRow, error) {
	m, err := scanChatMessage(tx.QueryRow(ctx, `SELECT `+chatMessageCols+` FROM message m LEFT JOIN media md ON md.id = m.media_id
		WHERE m.conversation_id = $1::uuid AND m.id = $2::uuid`, conv, id))
	return m, translate(err)
}

// MessageByClientKey finds the message a sender already stored under key.
func MessageByClientKey(ctx context.Context, tx pgx.Tx, sender, key string) (*ChatMessageRow, error) {
	m, err := scanChatMessage(tx.QueryRow(ctx, `SELECT `+chatMessageCols+` FROM message m LEFT JOIN media md ON md.id = m.media_id
		WHERE m.sender_id = $1::uuid AND m.client_key = $2`, sender, key))
	return m, translate(err)
}

// MessageWindow bounds what a member may read: from when they joined, and to
// when they left.
type MessageWindow struct {
	From  time.Time
	Until *time.Time
}

// Page is a keyset position: before or after a message.
type MessagePos struct {
	At time.Time
	ID string
}

// MessagePosition is where a message sits, for before= and after=.
func MessagePosition(ctx context.Context, tx pgx.Tx, conv, id string) (*MessagePos, error) {
	var p MessagePos
	err := tx.QueryRow(ctx, `SELECT created_at, id::text FROM message WHERE conversation_id = $1::uuid AND id = $2::uuid`, conv, id).Scan(&p.At, &p.ID)
	if err != nil {
		return nil, translate(err)
	}
	return &p, nil
}

// ListChatMessages reads a page: newest first before a position (or from the
// newest), oldest first after one.
func ListChatMessages(ctx context.Context, tx pgx.Tx, conv string, w MessageWindow, before, after *MessagePos, limit int) ([]ChatMessageRow, error) {
	cond, order := ``, `DESC`
	args := []any{conv, w.From, w.Until, limit}
	switch {
	case after != nil:
		cond, order = ` AND (m.created_at, m.id) > ($5, $6::uuid)`, `ASC`
		args = append(args, after.At, after.ID)
	case before != nil:
		cond = ` AND (m.created_at, m.id) < ($5, $6::uuid)`
		args = append(args, before.At, before.ID)
	}
	rows, err := tx.Query(ctx, `SELECT `+chatMessageCols+` FROM message m LEFT JOIN media md ON md.id = m.media_id
		WHERE m.conversation_id = $1::uuid AND m.created_at >= $2 AND ($3::timestamptz IS NULL OR m.created_at <= $3)`+cond+`
		ORDER BY m.created_at `+order+`, m.id `+order+` LIMIT $4`, args...)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanChatMessage)
}

// Tombstone erases a message's content and keeps its row (data-model.md §7.3).
func Tombstone(ctx context.Context, tx pgx.Tx, conv, id string) error {
	if _, err := tx.Exec(ctx, `DELETE FROM message_attachment a USING message m
		WHERE a.message_id = m.id AND m.conversation_id = $1::uuid AND m.id = $2::uuid`, conv, id); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE message SET body = NULL, media_id = NULL, reaction = NULL, shared_ref = NULL, deleted_at = now()
		WHERE conversation_id = $1::uuid AND id = $2::uuid AND deleted_at IS NULL`, conv, id)
	return err
}

// QuotedRow is a message a reply quotes, as the viewer may read it.
type QuotedRow struct {
	ID       string
	SenderID *string
	Kind     string
	Body     *string
	Deleted  bool
	Photos   int
}

// QuotedMessages reads the messages a page of replies quotes, only those the
// viewer's membership window covers.
func QuotedMessages(ctx context.Context, tx pgx.Tx, viewer string, ids []string) (map[string]QuotedRow, error) {
	out := map[string]QuotedRow{}
	if len(ids) == 0 {
		return out, nil
	}
	rows, err := tx.Query(ctx, `SELECT m.id::text, m.sender_id::text, m.kind, m.body, m.deleted_at IS NOT NULL,
			(SELECT count(*) FROM message_attachment a WHERE a.message_id = m.id)
		FROM message m JOIN conversation_member cm ON cm.conversation_id = m.conversation_id AND cm.account_id = $1::uuid
		WHERE m.id = ANY($2::uuid[]) AND m.created_at >= cm.joined_at AND (cm.left_at IS NULL OR m.created_at <= cm.left_at)`, viewer, ids)
	if err != nil {
		return nil, err
	}
	list, err := collect(rows, func(r pgx.Row) (*QuotedRow, error) {
		var q QuotedRow
		err := r.Scan(&q.ID, &q.SenderID, &q.Kind, &q.Body, &q.Deleted, &q.Photos)
		return &q, err
	})
	if err != nil {
		return nil, err
	}
	for _, q := range list {
		out[q.ID] = q
	}
	return out, nil
}

// MarkConversationRead moves the read marker forward, never back.
func MarkConversationRead(ctx context.Context, tx pgx.Tx, conv, account string, pos MessagePos, id string) error {
	_, err := tx.Exec(ctx, `UPDATE conversation_member m SET last_read_message_id = $3::uuid
		WHERE m.conversation_id = $1::uuid AND m.account_id = $2::uuid
			AND (m.last_read_message_id IS NULL OR NOT EXISTS (
				SELECT 1 FROM message lr WHERE lr.id = m.last_read_message_id AND (lr.created_at, lr.id) >= ($4, $3::uuid)))`,
		conv, account, id, pos.At)
	return err
}

// SentSince counts what a sender stored in a conversation since a time, deleted ones too.
func SentSince(ctx context.Context, tx pgx.Tx, conv, sender string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM message WHERE conversation_id = $1::uuid AND sender_id = $2::uuid AND created_at >= $3`,
		conv, sender, since).Scan(&n)
	return n, err
}

// ── Limits ──────────────────────────────────────────────────────────────

func MessagesSentSince(ctx context.Context, tx pgx.Tx, sender string, window time.Duration) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM message WHERE sender_id = $1::uuid AND created_at > now() - make_interval(secs => $2)`,
		sender, window.Seconds()).Scan(&n)
	return n, err
}

// ConversationsStartedSince counts conversations the account created; only
// counts those whose other member does not follow it.
func ConversationsStartedSince(ctx context.Context, tx pgx.Tx, creator string, window time.Duration, strangersOnly bool) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(DISTINCT c.id) FROM conversation c
		LEFT JOIN conversation_member o ON o.conversation_id = c.id AND o.account_id <> $1::uuid
		WHERE c.created_by = $1::uuid AND c.created_at > now() - make_interval(secs => $2)
			AND (NOT $3 OR (c.kind = 'direct' AND NOT EXISTS (
				SELECT 1 FROM follow f JOIN designer_profile d ON d.id = f.designer_id
				WHERE f.follower_id = o.account_id AND d.account_id = $1::uuid)))`,
		creator, window.Seconds(), strangersOnly).Scan(&n)
	return n, err
}

// GroupStrangersAdded counts the people who do not follow the adder that the
// adder put into groups within a window: one for each group, so the same
// stranger in ten groups counts ten times.
func GroupStrangersAdded(ctx context.Context, tx pgx.Tx, adder string, window time.Duration) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM conversation_member o
		JOIN conversation c ON c.id = o.conversation_id AND c.kind = 'group'
		WHERE o.added_by = $1::uuid AND o.account_id <> $1::uuid AND o.joined_at > now() - make_interval(secs => $2)
			AND NOT EXISTS (SELECT 1 FROM follow f JOIN designer_profile d ON d.id = f.designer_id
				WHERE f.follower_id = o.account_id AND d.account_id = $1::uuid)`, adder, window.Seconds()).Scan(&n)
	return n, err
}

// LockRequests serializes what one sender writes into other people's Requests
// until the transaction ends: first the sender's key, which the day's and the
// hour's caps count under, then each stranger's pair key in sorted order, which
// one request per stranger counts under.
func LockRequests(ctx context.Context, tx pgx.Tx, sender string, strangers ...string) error {
	keys := []string{"msg_request:" + sender}
	pairs := make([]string, 0, len(strangers))
	for _, s := range strangers {
		pairs = append(pairs, "msg_request:"+sender+":"+s)
	}
	sort.Strings(pairs)
	for _, k := range append(keys, pairs...) {
		if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtextextended($1, 0))`, k); err != nil {
			return err
		}
	}
	return nil
}

// RequestOpenFrom reports that `from` put `account` into a conversation, direct
// or group, that `account` has neither accepted nor declined.
func RequestOpenFrom(ctx context.Context, tx pgx.Tx, from, account string) (bool, error) {
	var open bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM conversation_member
		WHERE account_id = $2::uuid AND added_by = $1::uuid AND state = 'requested')`, from, account).Scan(&open)
	return open, err
}

// RemovedWithin reports that `from` put `account` into a conversation and the
// account was removed from it, or left, within a window.
func RemovedWithin(ctx context.Context, tx pgx.Tx, from, account string, window time.Duration) (bool, error) {
	var gone bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM conversation_member
		WHERE account_id = $2::uuid AND added_by = $1::uuid AND state IN ('removed', 'left')
			AND left_at > now() - make_interval(secs => $3))`, from, account, window.Seconds()).Scan(&gone)
	return gone, err
}

// SameBodyToStrangers counts the conversations a sender sent this text to
// within a window where the other side does not follow them: a direct one, or
// a group where that account is still in Requests.
func SameBodyToStrangers(ctx context.Context, tx pgx.Tx, sender, body string, window time.Duration) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(DISTINCT m.conversation_id) FROM message m
		JOIN conversation c ON c.id = m.conversation_id
		JOIN conversation_member o ON o.conversation_id = c.id AND o.account_id <> $1::uuid AND (c.kind = 'direct' OR o.state = 'requested')
		WHERE m.sender_id = $1::uuid AND m.body = $2 AND m.created_at > now() - make_interval(secs => $3)
			AND NOT EXISTS (SELECT 1 FROM follow f JOIN designer_profile d ON d.id = f.designer_id
				WHERE f.follower_id = o.account_id AND d.account_id = $1::uuid)`, sender, body, window.Seconds()).Scan(&n)
	return n, err
}

// ── Attachments ─────────────────────────────────────────────────────────

func ReserveAttachment(ctx context.Context, tx pgx.Tx, batch, conv, account string) error {
	_, err := tx.Exec(ctx, `INSERT INTO conversation_attachment (batch_id, conversation_id, account_id) VALUES ($1::uuid, $2::uuid, $3::uuid)`,
		batch, conv, account)
	return err
}

// AttachmentMedia is an uploaded image and the conversation its batch was reserved for.
type AttachmentMedia struct {
	MediaRow
	ConversationID string
	Used           bool
}

func GetAttachmentMedia(ctx context.Context, tx pgx.Tx, mediaID string) (*AttachmentMedia, error) {
	var a AttachmentMedia
	err := tx.QueryRow(ctx, `SELECT m.id::text, m.batch_id::text, m.account_id::text, m.kind, m.position, m.object_key, m.width, m.height,
			m.size_bytes, m.stage, ca.conversation_id::text, EXISTS (SELECT 1 FROM message_attachment x WHERE x.media_id = m.id)
		FROM media m JOIN conversation_attachment ca ON ca.batch_id = m.batch_id WHERE m.id = $1::uuid`, mediaID).
		Scan(&a.ID, &a.BatchID, &a.AccountID, &a.Kind, &a.Position, &a.Key, &a.Width, &a.Height, &a.Size, &a.Stage, &a.ConversationID, &a.Used)
	if err != nil {
		return nil, translate(err)
	}
	return &a, nil
}

// DropMedia removes an image row after its message was erased; the message's
// attachment rows go with it.
func DropMedia(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `DELETE FROM media WHERE id = $1::uuid`, id)
	return err
}

// ── Realtime tickets ────────────────────────────────────────────────────

func TicketsIssuedSince(ctx context.Context, tx pgx.Tx, account string, window time.Duration) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM ws_ticket WHERE account_id = $1::uuid AND created_at > now() - make_interval(secs => $2)`,
		account, window.Seconds()).Scan(&n)
	return n, err
}

func RecordTicket(ctx context.Context, tx pgx.Tx, jti, account string, expires time.Time) error {
	if _, err := tx.Exec(ctx, `DELETE FROM ws_ticket WHERE account_id = $1::uuid AND created_at < now() - interval '1 hour'`, account); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `INSERT INTO ws_ticket (jti, account_id, expires_at) VALUES ($1::uuid, $2::uuid, $3)`, jti, account, expires)
	return err
}

// ── Shared items ────────────────────────────────────────────────────────

// SharedAvailable reports which shared items the viewer can still open: a look or a
// Reel that is not hidden, a story that has not expired or been removed and that
// the viewer may see.
func SharedAvailable(ctx context.Context, tx pgx.Tx, viewerID string, refs []model.SharedRef) (map[string]bool, error) {
	out := map[string]bool{}
	var posts, stories []string
	for _, r := range refs {
		if r.Type == "story" {
			stories = append(stories, r.ID)
		} else {
			posts = append(posts, r.ID)
		}
	}
	for _, q := range []struct {
		ids  []string
		sql  string
		args []any
	}{
		{posts, `SELECT p.id::text FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
			WHERE p.id = ANY($1::uuid[]) AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND (p.press_until IS NULL OR p.press_until <= now()) AND ` + replayAccess("$2"), []any{viewerID}},
		{stories, `SELECT s.id::text` + storyFrom + ` WHERE s.id = ANY($1::uuid[]) AND s.deleted_at IS NULL AND NOT s.hidden_by_moderation
			AND s.expires_at > now() AND (s.author_id = $2::uuid OR (a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked($2::uuid, a.id) AND ` +
			storyAudienceFor("$2::uuid") + `))`, []any{viewerID}},
	} {
		if len(q.ids) == 0 {
			continue
		}
		rows, err := tx.Query(ctx, q.sql, append([]any{q.ids}, q.args...)...)
		if err != nil {
			return nil, err
		}
		list, err := collect(rows, func(r pgx.Row) (*string, error) {
			var s string
			return &s, r.Scan(&s)
		})
		if err != nil {
			return nil, err
		}
		for _, id := range list {
			out[id] = true
		}
	}
	return out, nil
}

// ── The caller's own notification rows for messages ─────────────────────

// PutMessageNotification keeps one unread row per conversation and person:
// a new message moves it to the top with the new text.
func PutMessageNotification(ctx context.Context, tx pgx.Tx, n NewNotification) (id string, at time.Time, err error) {
	err = tx.QueryRow(ctx, `UPDATE notification SET text = $4, actor = $5, actor_account_id = $6, created_at = now()
		WHERE id = (SELECT id FROM notification WHERE account_id = $1::uuid AND kind = $2 AND payload_ref = $3 AND read_at IS NULL
			ORDER BY created_at DESC LIMIT 1) RETURNING id::text, created_at`,
		n.AccountID, n.Kind, n.PayloadRef, n.Text, jsonOrNil(n.Actor), actorAccount(n.Actor)).Scan(&id, &at)
	if errors.Is(err, pgx.ErrNoRows) {
		return InsertNotification(ctx, tx, n)
	}
	return id, at, err
}

// PostShareable reports whether a look or Reel can be shared by the caller:
// not hidden, ready to play, and its designer not blocked either way.
func PostShareable(ctx context.Context, tx pgx.Tx, id, me string, kinds []string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM post p JOIN designer_profile d ON d.id = p.designer_id JOIN account a ON a.id = d.account_id
		WHERE p.id = $1::uuid AND p.hidden_at IS NULL AND p.playback_state = 'ready' AND (p.press_until IS NULL OR p.press_until <= now()) AND p.kind = ANY($3)
			AND `+replayAccess("$2")+`
			AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = $2::uuid AND b.blocked_id = d.account_id)
				OR (b.blocker_id = d.account_id AND b.blocked_id = $2::uuid)))`, id, me, kinds).Scan(&ok)
	return ok, err
}

// StoryShareable reports whether a story is live, its author not blocked either
// way, and the story one the caller may see (its author's own, or its audience).
func StoryShareable(ctx context.Context, tx pgx.Tx, id, me string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1`+storyFrom+` WHERE s.id = $1::uuid AND s.deleted_at IS NULL
		AND NOT s.hidden_by_moderation AND s.expires_at > now()
		AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = $2::uuid AND b.blocked_id = s.author_id)
			OR (b.blocker_id = s.author_id AND b.blocked_id = $2::uuid))
		AND (s.author_id = $2::uuid OR `+storyAudienceFor("$2::uuid")+`))`, id, me).Scan(&ok)
	return ok, err
}

// TypingAudience lists the active members of a conversation other than
// `account`, when `account` is itself an active member, leaving out anyone
// blocked in either direction.
func TypingAudience(ctx context.Context, tx pgx.Tx, conv, account string) ([]string, error) {
	rows, err := tx.Query(ctx, `SELECT o.account_id::text FROM conversation_member me
		JOIN conversation_member o ON o.conversation_id = me.conversation_id AND o.account_id <> me.account_id AND o.state = 'active'
		WHERE me.conversation_id = $1::uuid AND me.account_id = $2::uuid AND me.state = 'active'
		AND NOT EXISTS (SELECT 1 FROM block b WHERE (b.blocker_id = me.account_id AND b.blocked_id = o.account_id)
			OR (b.blocker_id = o.account_id AND b.blocked_id = me.account_id))
		ORDER BY o.joined_at, o.account_id`, conv, account)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []string
	for rows.Next() {
		var id string
		if err := rows.Scan(&id); err != nil {
			return nil, err
		}
		out = append(out, id)
	}
	return out, rows.Err()
}

// ── Fan-out ─────────────────────────────────────────────────────────────

// FanoutReportText is the detail of the staff-review report a fan-out files.
const FanoutReportText = "Reached more than 25 accounts that do not follow them in an hour: review for restrict_messaging"

// RecordFanout stores one call's attempts at accounts that do not follow the
// sender and returns how many different accounts the sender has reached or tried
// to reach within the window. Rows older than a day are dropped as it goes.
func RecordFanout(ctx context.Context, tx pgx.Tx, sender string, targets []string, window time.Duration) (int, error) {
	if _, err := tx.Exec(ctx, `INSERT INTO fanout_attempt (sender_id, target_id) SELECT $1::uuid, t FROM unnest($2::uuid[]) AS t`, sender, targets); err != nil {
		return 0, err
	}
	if _, err := tx.Exec(ctx, `DELETE FROM fanout_attempt WHERE sender_id = $1::uuid AND at < now() - interval '1 day'`, sender); err != nil {
		return 0, err
	}
	var n int
	err := tx.QueryRow(ctx, `SELECT count(DISTINCT target_id) FROM fanout_attempt WHERE sender_id = $1::uuid AND at > now() - make_interval(secs => $2)`,
		sender, window.Seconds()).Scan(&n)
	return n, err
}

// FileFanoutReport puts the sender in the staff queue (a system report on the
// account, reason other) unless one is already open for the same fan-out.
func FileFanoutReport(ctx context.Context, tx pgx.Tx, sender string) error {
	if _, err := tx.Exec(ctx, `SELECT pg_advisory_xact_lock(hashtext('fanout:' || $1::text))`, sender); err != nil {
		return err
	}
	var open bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM report WHERE source = 'system' AND subject_kind = 'account' AND subject_id = $1
		AND status = 'open' AND detail = $2)`, sender, FanoutReportText).Scan(&open); err != nil || open {
		return err
	}
	var username string
	if err := tx.QueryRow(ctx, `SELECT username FROM account WHERE id = $1::uuid`, sender).Scan(&username); err != nil {
		return err
	}
	return LiveInsertSystemReport(ctx, tx, "account", sender, "other", FanoutReportText, username)
}
