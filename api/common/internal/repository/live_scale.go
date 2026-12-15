package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// LiveScaleFacts are the columns migration 0095 adds to a stream.
type LiveScaleFacts struct {
	Access         string
	AutoHighlights bool
	PlaybackKind   string
	CurrentLookID  *string
}

// LiveScaleOf reads the scale columns of several streams in one query.
func LiveScaleOf(ctx context.Context, tx pgx.Tx, ids []string) (map[string]LiveScaleFacts, error) {
	rows, err := tx.Query(ctx, `SELECT id::text, access, auto_highlights, playback_kind, current_look_id::text FROM live_stream WHERE id::text = ANY($1)`, ids)
	if err != nil {
		return nil, err
	}
	out := map[string]LiveScaleFacts{}
	defer rows.Close()
	for rows.Next() {
		var id string
		var f LiveScaleFacts
		if err := rows.Scan(&id, &f.Access, &f.AutoHighlights, &f.PlaybackKind, &f.CurrentLookID); err != nil {
			return nil, err
		}
		out[id] = f
	}
	return out, rows.Err()
}

// LiveSetScale writes the host's settings of a stream.
func LiveSetScale(ctx context.Context, tx pgx.Tx, id, access string, autoHighlights bool) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET access = $2, auto_highlights = $3 WHERE id = $1`, id, access, autoHighlights)
	return err
}

// LiveSetPlaybackKind records what the provider said the playback is.
func LiveSetPlaybackKind(ctx context.Context, tx pgx.Tx, id, kind string) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET playback_kind = $2 WHERE id = $1`, id, kind)
	return err
}

// HoldsEventTicket reports whether the account bought a ticket to the event.
func HoldsEventTicket(ctx context.Context, tx pgx.Tx, accountID, eventID string) (bool, error) {
	var held bool
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM ticket t WHERE t.event_id = $1 AND t.buyer_id = $2)`, eventID, accountID).Scan(&held)
	})
	return held, err
}

// DesignerInLineup reports whether the designer accepted an invite to the event.
func DesignerInLineup(ctx context.Context, tx pgx.Tx, eventID, designerID string) (bool, error) {
	var in bool
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM event_invite i WHERE i.event_id = $1 AND i.designer_id = $2 AND i.state = 'accepted')`,
			eventID, designerID).Scan(&in)
	})
	return in, err
}

// EventTierCount is how many ticket tiers the event sells.
func EventTierCount(ctx context.Context, tx pgx.Tx, eventID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM event_ticket_tier WHERE event_id = $1`, eventID).Scan(&n)
	return n, err
}

// ticketedReplayGate hides a ticketed show's replay from everyone but its
// author, the event's host and ticket holders. $1 is the viewer.
var ticketedReplayGate = ` AND ` + replayAccess("$1")

// replayAccess is the one rule for who may read a replay, for the viewer given as the SQL of their
// account id: a replay its host hid shows to the host alone, and a ticketed show's replay to
// the host, the event's organisers and ticket holders; a ticketed stream with no event has no
// holders, so its replay is the host's alone. Posts of other kinds pass.
func replayAccess(viewer string) string {
	v := viewer + `::uuid`
	return `(p.kind <> 'replay' OR ((p.host_hidden_at IS NULL OR a.id IS NOT DISTINCT FROM ` + v + `) AND NOT EXISTS (
		SELECT 1 FROM live_stream ls WHERE ls.replay_post_id = p.id AND ls.access = 'ticketed'
			AND a.id IS DISTINCT FROM ` + v + `
			AND NOT EXISTS (SELECT 1 FROM ticket t WHERE t.event_id = ls.event_id AND t.buyer_id = ` + v + `)
			AND NOT EXISTS (SELECT 1 FROM event e WHERE e.id = ls.event_id AND (e.created_by = ` + v + ` OR e.organiser_id = ` + v + ` OR
				e.host_id IN (SELECT dp.id FROM designer_profile dp WHERE dp.account_id = ` + v + `))))))`
}

// PublicReplayGate keeps a ticketed show's replay and a hidden one off public permalinks.
const publicReplayGate = ` AND (p.host_hidden_at IS NULL) AND NOT EXISTS (SELECT 1 FROM live_stream ls WHERE ls.replay_post_id = p.id AND ls.access = 'ticketed')`

// EnsureCreatorProfile gives an account the profile its posts are authored
// under; an organiser's reels are posted under their account this way.
func EnsureCreatorProfile(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	TouchAuth(tx, accountID)
	if _, err := tx.Exec(ctx, `INSERT INTO designer_profile (account_id, display_name, kind)
		SELECT id, display_name, 'organiser' FROM account WHERE id = $1 ON CONFLICT (account_id) DO NOTHING`, accountID); err != nil {
		return "", err
	}
	var id string
	err := tx.QueryRow(ctx, `SELECT id::text FROM designer_profile WHERE account_id = $1`, accountID).Scan(&id)
	return id, translate(err)
}

// ── Running order ───────────────────────────────────────────────────────

// PostDesigner is the designer who published a post, or ErrNotFound.
func PostDesigner(ctx context.Context, tx pgx.Tx, postID string) (string, error) {
	var d string
	err := tx.QueryRow(ctx, `SELECT designer_id::text FROM post WHERE id = $1 AND kind IN ('image', 'reel') AND hidden_at IS NULL`, postID).Scan(&d)
	return d, translate(err)
}

// LiveReplaceLooks sets the running order; a look that stays keeps its shown time.
func LiveReplaceLooks(ctx context.Context, tx pgx.Tx, streamID string, postIDs []string) error {
	if _, err := tx.Exec(ctx, `DELETE FROM live_look WHERE stream_id = $1 AND NOT (post_id::text = ANY($2))`, streamID, postIDs); err != nil {
		return err
	}
	for i, p := range postIDs {
		if _, err := tx.Exec(ctx, `INSERT INTO live_look (stream_id, post_id, position) VALUES ($1, $2, $3)
			ON CONFLICT (stream_id, post_id) DO UPDATE SET position = EXCLUDED.position`, streamID, p, i); err != nil {
			return err
		}
	}
	return nil
}

// LiveLooksOf lists the running order with each look's card.
func LiveLooksOf(ctx context.Context, tx pgx.Tx, streamID string) ([]model.LiveLook, error) {
	rows, err := tx.Query(ctx, `SELECT ll.id, ll.post_id, ll.position, ll.shown_at, coalesce(ll.id = l.current_look_id, false), p.caption, pm.object_key,
			a.id, a.username, a.display_name, a.avatar_url, coalesce(dp.verified, false), p.base_price_cents, p.currency::text,
			EXISTS (SELECT 1 FROM post_garment g WHERE g.post_id = p.id)
		FROM live_look ll JOIN live_stream l ON l.id = ll.stream_id JOIN post p ON p.id = ll.post_id
			JOIN designer_profile dp ON dp.id = p.designer_id JOIN account a ON a.id = dp.account_id
			LEFT JOIN LATERAL (SELECT object_key FROM post_media WHERE post_id = p.id ORDER BY position LIMIT 1) pm ON true
		WHERE ll.stream_id = $1 AND p.hidden_at IS NULL AND p.kind <> 'replay' AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE ORDER BY ll.position`, streamID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.LiveLook, error) {
		var k model.LiveLook
		err := r.Scan(&k.ID, &k.PostID, &k.Position, &k.ShownAt, &k.Current, &k.Caption, &k.CoverKey,
			&k.Designer.ID, &k.Designer.Username, &k.Designer.DisplayName, &k.Designer.AvatarURL, &k.Designer.Verified, &k.PriceMinor, &k.Currency, &k.TryOnReady)
		k.Designer.IsDesigner = true
		k.Orderable = k.PriceMinor != nil
		return &k, err
	})
}

// LiveShowLook makes a look of the stream the one on the runway now.
func LiveShowLook(ctx context.Context, tx pgx.Tx, streamID, lookID string) (bool, error) {
	var ok bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM live_look WHERE id = $1 AND stream_id = $2)`, lookID, streamID).Scan(&ok); err != nil || !ok {
		return false, err
	}
	if _, err := tx.Exec(ctx, `UPDATE live_look SET shown_at = coalesce(shown_at, now()) WHERE id = $1`, lookID); err != nil {
		return false, err
	}
	_, err := tx.Exec(ctx, `UPDATE live_stream SET current_look_id = $2 WHERE id = $1`, streamID, lookID)
	return true, err
}

// ── Chat moderation ─────────────────────────────────────────────────────

func LiveMuteViewer(ctx context.Context, tx pgx.Tx, streamID, accountID, by string) error {
	_, err := tx.Exec(ctx, `INSERT INTO live_mute (stream_id, account_id, muted_by) VALUES ($1, $2, $3) ON CONFLICT DO NOTHING`, streamID, accountID, by)
	return err
}

func LiveUnmuteViewer(ctx context.Context, tx pgx.Tx, streamID, accountID string) error {
	_, err := tx.Exec(ctx, `DELETE FROM live_mute WHERE stream_id = $1 AND account_id = $2`, streamID, accountID)
	return err
}

func LiveIsMuted(ctx context.Context, tx pgx.Tx, streamID, accountID string) (bool, error) {
	var m bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM live_mute WHERE stream_id = $1 AND account_id = $2)`, streamID, accountID).Scan(&m)
	return m, err
}

// LiveHideComment hides one comment of the stream; it reports whether one was hidden.
func LiveHideComment(ctx context.Context, tx pgx.Tx, streamID, commentID string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE live_comment SET hidden_by_moderation = true, pinned = false WHERE id = $1 AND stream_id = $2`, commentID, streamID)
	return tag.RowsAffected() > 0, err
}

// LiveCommentAuthor is the account that wrote a comment of the stream.
func LiveCommentAuthor(ctx context.Context, tx pgx.Tx, streamID, commentID string) (string, error) {
	var a string
	err := tx.QueryRow(ctx, `SELECT author_id::text FROM live_comment WHERE id = $1 AND stream_id = $2`, commentID, streamID).Scan(&a)
	return a, translate(err)
}

// LiveFollows reports whether the account follows the stream's host.
func LiveFollows(ctx context.Context, tx pgx.Tx, accountID, designerID string) (bool, error) {
	var f bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM follow WHERE follower_id = $1 AND designer_id = $2)`, accountID, designerID).Scan(&f)
	return f, err
}

// ── Pulses ──────────────────────────────────────────────────────────────

// LivePulse is one minute of a stream.
type LivePulse struct {
	Minute    int
	Viewers   int
	Reactions int
	Comments  int
}

// LiveWritePulse stores a minute; a second write keeps the larger counts.
func LiveWritePulse(ctx context.Context, tx pgx.Tx, streamID string, p LivePulse) error {
	_, err := tx.Exec(ctx, `INSERT INTO live_pulse (stream_id, minute, viewers, reactions, comments) VALUES ($1, $2, $3, $4, $5)
		ON CONFLICT (stream_id, minute) DO UPDATE SET viewers = greatest(live_pulse.viewers, EXCLUDED.viewers),
			reactions = greatest(live_pulse.reactions, EXCLUDED.reactions), comments = greatest(live_pulse.comments, EXCLUDED.comments)`,
		streamID, p.Minute, p.Viewers, p.Reactions, p.Comments)
	return err
}

func LivePulses(ctx context.Context, tx pgx.Tx, streamID string) ([]LivePulse, error) {
	rows, err := tx.Query(ctx, `SELECT minute, viewers, reactions, comments FROM live_pulse WHERE stream_id = $1 ORDER BY minute`, streamID)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*LivePulse, error) {
		var p LivePulse
		return &p, r.Scan(&p.Minute, &p.Viewers, &p.Reactions, &p.Comments)
	})
}

// LiveCommentsSince counts a stream's comments written since the time.
func LiveCommentsSince(ctx context.Context, tx pgx.Tx, streamID string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM live_comment WHERE stream_id = $1 AND created_at > $2`, streamID, since).Scan(&n)
	return n, err
}

// ── Highlights ──────────────────────────────────────────────────────────

type NewHighlight struct {
	StreamID string
	Source   string
	StartS   int
	EndS     int
	Caption  string
	Score    int
}

// LiveInsertHighlight adds a clip request; an equal window already asked for returns its id with created false.
func LiveInsertHighlight(ctx context.Context, tx pgx.Tx, n NewHighlight) (id string, created bool, err error) {
	err = tx.QueryRow(ctx, `INSERT INTO live_highlight (stream_id, source, start_s, end_s, caption, score) VALUES ($1, $2, $3, $4, $5, $6)
		ON CONFLICT (stream_id, start_s, end_s) WHERE status <> 'discarded' DO NOTHING RETURNING id`,
		n.StreamID, n.Source, n.StartS, n.EndS, n.Caption, n.Score).Scan(&id)
	if err == pgx.ErrNoRows {
		err = tx.QueryRow(ctx, `SELECT id FROM live_highlight WHERE stream_id = $1 AND start_s = $2 AND end_s = $3 AND status <> 'discarded'`,
			n.StreamID, n.StartS, n.EndS).Scan(&id)
		return id, false, err
	}
	return id, err == nil, err
}

// LiveHighlightRow is a highlight with what posting it needs.
type LiveHighlightRow struct {
	model.LiveHighlight
	StreamID string
	ClipKey  *string
}

const highlightCols = `id, stream_id, source, start_s, end_s, caption, status, post_id, created_at, clip_object_key`

func scanHighlight(r pgx.Row) (*LiveHighlightRow, error) {
	var h LiveHighlightRow
	err := r.Scan(&h.ID, &h.StreamID, &h.Source, &h.StartS, &h.EndS, &h.Caption, &h.Status, &h.PostID, &h.CreatedAt, &h.ClipKey)
	return &h, translate(err)
}

func LiveHighlightByID(ctx context.Context, tx pgx.Tx, id string, forUpdate bool) (*LiveHighlightRow, error) {
	q := `SELECT ` + highlightCols + ` FROM live_highlight WHERE id = $1`
	if forUpdate {
		q += ` FOR UPDATE`
	}
	return scanHighlight(tx.QueryRow(ctx, q, id))
}

func LiveHighlightsOf(ctx context.Context, tx pgx.Tx, streamID string) ([]LiveHighlightRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+highlightCols+` FROM live_highlight WHERE stream_id = $1 AND status <> 'discarded' ORDER BY created_at, id`, streamID)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanHighlight)
}

// LiveHighlightReady stores the clip's object once the provider made it.
func LiveHighlightReady(ctx context.Context, tx pgx.Tx, id, key string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE live_highlight SET status = 'ready', clip_object_key = $2 WHERE id = $1 AND status = 'requested'`, id, key)
	return tag.RowsAffected() > 0, err
}

func LiveHighlightFailed(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_highlight SET status = 'failed' WHERE id = $1 AND status = 'requested'`, id)
	return err
}

func LiveHighlightPosted(ctx context.Context, tx pgx.Tx, id, postID string) error {
	_, err := tx.Exec(ctx, `UPDATE live_highlight SET status = 'posted', post_id = $2 WHERE id = $1`, id, postID)
	return err
}

func LiveHighlightDiscard(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_highlight SET status = 'discarded' WHERE id = $1 AND status IN ('requested', 'ready', 'failed')`, id)
	return err
}

// LiveInsertHighlightReel writes the reel post of a clip and its transcode job.
func LiveInsertHighlightReel(ctx context.Context, tx pgx.Tx, designerID, ownerID, caption string, durationMS int, sourceKey string) (postID, jobID, requestID string, err error) {
	if err = tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days, kind, duration_ms, playback_state)
		VALUES ($1, $2, 14, 'reel', $3, 'processing') RETURNING id`, designerID, caption, durationMS).Scan(&postID); err != nil {
		return "", "", "", err
	}
	if _, err = tx.Exec(ctx, `INSERT INTO post_media (post_id, position, object_key, alt_text, width, height, kind, duration_ms)
		VALUES ($1, 0, $2, '', 1080, 1920, 'video', $3)`, postID, sourceKey, durationMS); err != nil {
		return "", "", "", err
	}
	err = Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `INSERT INTO media_job (owner_id, post_id, source_object_key) VALUES ($1, $2, $3) RETURNING id, request_id`,
			ownerID, postID, sourceKey).Scan(&jobID, &requestID)
	})
	return postID, jobID, requestID, err
}
