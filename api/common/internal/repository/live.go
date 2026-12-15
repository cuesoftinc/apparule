package repository

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/model"
)

// VisibleKinds gains the live and event rows of the activity sheet (D82).
func init() {
	VisibleKinds = append(VisibleKinds, "event_reminder", "live_started")
}

// liveViewerArg turns "" (a system read) into NULL, so "followed" reads false
// and the block test passes.
func liveViewerArg(viewerID string) any {
	if viewerID == "" {
		return nil
	}
	return viewerID
}

// LiveRow is a live_stream row with everything a handler decides on.
type LiveRow struct {
	model.LiveStream
	HostAccountID     string
	HostDesignerID    string
	Manifest          *string
	IngestSealed      []byte
	StreamKeyHash     *string
	IngestConnectedAt *time.Time
	IngestLostAt      *time.Time
	EndedAt           *time.Time
	EndedReason       *string
	Peak              int
	Unique            int
	CommentCount      int
	HeartCount        int
	RecordingKey      *string
	RecordingDuration *int
	ReplayPostID      *string
	CreatedAt         time.Time
	HostSuspended     bool
}

// Ready reports whether the provider last saw the encoder connect.
func (l *LiveRow) EncoderConnected() bool {
	return l.IngestConnectedAt != nil && (l.IngestLostAt == nil || l.IngestConnectedAt.After(*l.IngestLostAt))
}

const liveCols = `l.id, coalesce(l.host_id::text, ''), ha.id, ha.username, ha.display_name, ha.avatar_url, coalesce(d.verified, false),
	l.title, l.status, cm.object_key, l.event_id, l.scheduled_at, l.started_at, l.comments_slow_mode_s,
	l.playback_manifest, l.ingest_sealed, l.stream_key_hash, l.ingest_connected_at, l.ingest_lost_at,
	l.ended_at, l.ended_reason, l.peak_viewers, l.unique_viewers, l.comment_count, l.heart_count,
	l.recording_object_key, l.recording_duration_s, l.replay_post_id, l.created_at, (ha.suspended_at IS NOT NULL OR ha.parent_held IS TRUE),
	l.look_post_id, l.comments_enabled,
	EXISTS (SELECT 1 FROM follow f WHERE f.follower_id = $1 AND f.designer_id = l.host_id) AS followed`

const liveHostJoin = ` LEFT JOIN designer_profile d ON d.id = l.host_id JOIN account ha ON ha.id = coalesce(d.account_id, l.organiser_id)`

const liveFrom = ` FROM live_stream l` + liveHostJoin + `
	LEFT JOIN media cm ON cm.id = l.cover_media_id`

func scanLive(r pgx.Row) (*LiveRow, error) {
	var l LiveRow
	var slow int16
	err := r.Scan(&l.ID, &l.HostDesignerID, &l.Host.ID, &l.Host.Username, &l.Host.DisplayName, &l.Host.AvatarURL, &l.Host.Verified,
		&l.Title, &l.Status, &l.CoverKey, &l.EventID, &l.ScheduledAt, &l.StartedAt, &slow,
		&l.Manifest, &l.IngestSealed, &l.StreamKeyHash, &l.IngestConnectedAt, &l.IngestLostAt,
		&l.EndedAt, &l.EndedReason, &l.Peak, &l.Unique, &l.CommentCount, &l.HeartCount,
		&l.RecordingKey, &l.RecordingDuration, &l.ReplayPostID, &l.CreatedAt, &l.HostSuspended,
		&l.LookPostID, &l.CommentsEnabled, &l.Followed)
	if err != nil {
		return nil, translate(err)
	}
	l.HostAccountID = l.Host.ID
	l.Host.IsDesigner = l.HostDesignerID != ""
	l.CommentsSlowModeS = int(slow)
	return &l, nil
}

// LiveByID reads one stream as viewerID ("" for the system). forUpdate locks
// the row for the caller's transaction.
func LiveByID(ctx context.Context, tx pgx.Tx, viewerID, id string, forUpdate bool) (*LiveRow, error) {
	q := `SELECT ` + liveCols + liveFrom + ` WHERE l.id = $2`
	if forUpdate {
		q += ` FOR UPDATE OF l`
	}
	return scanLive(tx.QueryRow(ctx, q, liveViewerArg(viewerID), id))
}

type NewLive struct {
	HostDesignerID  string
	HostOrganiserID string
	Title           string
	EventID         *string
	CoverMediaID    *string
	ScheduledAt     *time.Time
	Status          string
	LookPostID      *string
	CommentsOff     bool
}

func InsertLive(ctx context.Context, tx pgx.Tx, n NewLive) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `INSERT INTO live_stream (host_id, event_id, title, cover_media_id, scheduled_at, status, look_post_id, comments_enabled, organiser_id)
		VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) RETURNING id`, nullIfEmpty(n.HostDesignerID), n.EventID, n.Title, n.CoverMediaID, n.ScheduledAt, n.Status,
		n.LookPostID, !n.CommentsOff, nullIfEmpty(n.HostOrganiserID)).Scan(&id)
	return id, translate(err)
}

// OwnLook is whether the post is a look the designer published.
func OwnLook(ctx context.Context, tx pgx.Tx, designerID, postID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM post WHERE id = $1 AND designer_id = $2 AND kind IN ('image', 'reel'))`, postID, designerID).Scan(&ok)
	return ok, err
}

// LiveNewFollowers counts the people who followed the designer while the live ran.
func LiveNewFollowers(ctx context.Context, tx pgx.Tx, designerID string, from, to time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM follow WHERE designer_id = $1 AND created_at BETWEEN $2 AND $3`, designerID, from, to).Scan(&n)
	return n, err
}

// LiveOpenFor returns the host account's preparing or live stream id, if any.
func LiveOpenFor(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT l.id FROM live_stream l LEFT JOIN designer_profile d ON d.id = l.host_id
		WHERE coalesce(d.account_id, l.organiser_id) = $1 AND l.status IN ('preparing', 'live')`, accountID).Scan(&id)
	return id, translate(err)
}

func CountLiveCreatedSince(ctx context.Context, tx pgx.Tx, accountID string, since time.Time) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM live_stream l LEFT JOIN designer_profile d ON d.id = l.host_id
		WHERE coalesce(d.account_id, l.organiser_id) = $1 AND l.created_at > $2`, accountID, since).Scan(&n)
	return n, err
}

// LiveVisibleFilter keeps blocked pairs and suspended hosts out of public lists.
const liveVisible = ` AND ha.suspended_at IS NULL AND ha.parent_held IS NOT TRUE AND NOT app_blocked(ha.id, $1)`

// LiveNow lists live streams, followed hosts first.
func LiveNow(ctx context.Context, tx pgx.Tx, viewerID string, limit int) ([]LiveRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+liveCols+liveFrom+` WHERE l.status = 'live'`+liveVisible+`
		ORDER BY followed DESC, l.started_at DESC, l.id LIMIT $2`, liveViewerArg(viewerID), limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanLive)
}

// LiveUpcoming lists scheduled streams that have not passed their start by over an hour.
func LiveUpcoming(ctx context.Context, tx pgx.Tx, viewerID string, now time.Time, limit int) ([]LiveRow, error) {
	rows, err := tx.Query(ctx, `SELECT `+liveCols+liveFrom+` WHERE l.status = 'scheduled' AND l.scheduled_at > $3`+liveVisible+`
		ORDER BY l.scheduled_at, l.id LIMIT $2`, liveViewerArg(viewerID), limit, now.Add(-time.Hour))
	if err != nil {
		return nil, err
	}
	return collect(rows, scanLive)
}

// LiveSetStarted moves a stream to live once the encoder is connected.
func LiveSetStarted(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET status = 'live', started_at = now() WHERE id = $1 AND status = 'preparing'`, id)
	return err
}

// LiveEnd ends an open stream; it reports whether this call ended it.
func LiveEnd(ctx context.Context, tx pgx.Tx, id, reason string, peak, unique int) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE live_stream SET status = 'ended', ended_at = now(), ended_reason = $2,
			peak_viewers = greatest(peak_viewers, $3), unique_viewers = greatest(unique_viewers, $4)
		WHERE id = $1 AND status IN ('scheduled', 'preparing', 'live')`, id, reason, peak, unique)
	return tag.RowsAffected() > 0, err
}

// LiveSetHearts stores the room's reaction total once it closes.
func LiveSetHearts(ctx context.Context, tx pgx.Tx, id string, n int) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET heart_count = greatest(heart_count, $2) WHERE id = $1`, id, n)
	return err
}

// LiveCut cuts an open stream; it reports whether this call cut it.
func LiveCut(ctx context.Context, tx pgx.Tx, id, reason string, peak, unique int) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE live_stream SET status = 'cut', ended_at = now(), ended_reason = 'cut', cut_reason = $2,
			peak_viewers = greatest(peak_viewers, $3), unique_viewers = greatest(unique_viewers, $4)
		WHERE id = $1 AND status IN ('scheduled', 'preparing', 'live')`, id, reason, peak, unique)
	return tag.RowsAffected() > 0, err
}

// LiveOpenChannel moves a scheduled stream to preparing when its channel opens.
func LiveOpenChannel(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE live_stream SET status = 'preparing' WHERE id = $1 AND status = 'scheduled'`, id)
	return tag.RowsAffected() > 0, translate(err)
}

// LiveSealIngest stores the encoder address and key from live.state channel_ready.
func LiveSealIngest(ctx context.Context, tx pgx.Tx, id, provider, channel, manifest, url, keyHash string, sealed []byte) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET provider = $2, provider_channel = $3, playback_manifest = $4, ingest_url = $5,
			stream_key_hash = $6, ingest_sealed = $7
		WHERE id = $1 AND status IN ('scheduled', 'preparing', 'live')`, id, provider, channel, manifest, url, keyHash, sealed)
	return err
}

// LiveClearIngest drops the sealed pair after the host read it.
func LiveClearIngest(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET ingest_sealed = NULL WHERE id = $1`, id)
	return err
}

// LiveInvalidateKey kills the issued key while a new one is made.
func LiveInvalidateKey(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET stream_key_hash = NULL, ingest_sealed = NULL,
			ingest_connected_at = NULL, ingest_lost_at = NULL WHERE id = $1`, id)
	return err
}

func LiveIngestConnected(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET ingest_connected_at = greatest(coalesce(ingest_connected_at, $2), $2) WHERE id = $1`, id, at)
	return err
}

func LiveIngestLost(ctx context.Context, tx pgx.Tx, id string, at time.Time) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET ingest_lost_at = greatest(coalesce(ingest_lost_at, $2), $2) WHERE id = $1`, id, at)
	return err
}

func LiveSetRecording(ctx context.Context, tx pgx.Tx, id, key string, durationS *int) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET recording_object_key = $2, recording_duration_s = $3 WHERE id = $1`, id, key, durationS)
	return err
}

func LiveClearRecording(ctx context.Context, tx pgx.Tx, id string) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET recording_object_key = NULL WHERE id = $1`, id)
	return err
}

func LiveSetSlowMode(ctx context.Context, tx pgx.Tx, id string, seconds int) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET comments_slow_mode_s = $2 WHERE id = $1`, id, seconds)
	return err
}

func LiveSetReplay(ctx context.Context, tx pgx.Tx, id, postID string) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET replay_post_id = $2 WHERE id = $1`, id, postID)
	return err
}

// LiveFlushCounts keeps the highest peak and unique counts seen.
func LiveFlushCounts(ctx context.Context, tx pgx.Tx, id string, peak, unique int) error {
	_, err := tx.Exec(ctx, `UPDATE live_stream SET peak_viewers = greatest(peak_viewers, $2), unique_viewers = greatest(unique_viewers, $3) WHERE id = $1`, id, peak, unique)
	return err
}

// LiveClaimFollowerPush reports whether the host may push to followers now
// (at most once an hour, D73) and records the push when it may.
func LiveClaimFollowerPush(ctx context.Context, tx pgx.Tx, id, designerID string) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE live_stream SET followers_notified_at = now() WHERE id = $1 AND NOT EXISTS (
		SELECT 1 FROM live_stream o WHERE o.host_id = $2 AND o.id <> $1 AND o.followers_notified_at > now() - interval '1 hour')`, id, designerID)
	return tag.RowsAffected() > 0, err
}

// LiveFollowerAccounts are the followers a live push reaches: not blocked either way, not suspended.
func LiveFollowerAccounts(ctx context.Context, tx pgx.Tx, designerID, hostAccountID string, limit int) ([]string, error) {
	return ids(ctx, tx, `SELECT a.id::text FROM follow f JOIN account a ON a.id = f.follower_id
		WHERE f.designer_id = $1 AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked(a.id, $2) ORDER BY f.created_at LIMIT $3`, designerID, hostAccountID, limit)
}

// liveChannelLead is how long before its start a scheduled stream's channel opens.
const liveChannelLead = 30 * time.Minute

// LiveStaleScheduled lists scheduled streams whose channel should open (liveChannelLead before they start).
func LiveStaleScheduled(ctx context.Context, tx pgx.Tx, now time.Time) ([]string, error) {
	return ids(ctx, tx, `SELECT l.id::text FROM live_stream l WHERE l.status = 'scheduled' AND l.scheduled_at <= $1
		AND NOT EXISTS (SELECT 1 FROM live_stream o WHERE o.host_id IS NOT DISTINCT FROM l.host_id AND o.organiser_id IS NOT DISTINCT FROM l.organiser_id AND o.status IN ('preparing', 'live'))
		ORDER BY l.scheduled_at`, now.Add(liveChannelLead))
}

// LiveExpiredPreparing lists streams that never went live within 30 minutes.
func LiveExpiredPreparing(ctx context.Context, tx pgx.Tx, now time.Time) ([]string, error) {
	return ids(ctx, tx, `SELECT id::text FROM live_stream WHERE status = 'preparing' AND coalesce(scheduled_at, created_at) < $1`, now.Add(-30*time.Minute))
}

// LiveOverCap lists live streams past the cap.
func LiveOverCap(ctx context.Context, tx pgx.Tx, now time.Time, cap time.Duration) ([]string, error) {
	return ids(ctx, tx, `SELECT id::text FROM live_stream WHERE status = 'live' AND started_at < $1`, now.Add(-cap))
}

// LiveIdle lists live streams whose encoder was lost for longer than idle.
func LiveIdle(ctx context.Context, tx pgx.Tx, now time.Time, idle time.Duration) ([]string, error) {
	return ids(ctx, tx, `SELECT id::text FROM live_stream WHERE status = 'live' AND ingest_lost_at < $1
		AND (ingest_connected_at IS NULL OR ingest_connected_at < ingest_lost_at)`, now.Add(-idle))
}

// LiveOpenIDs lists the streams currently live, for the minute flush.
func LiveOpenIDs(ctx context.Context, tx pgx.Tx) ([]string, error) {
	return ids(ctx, tx, `SELECT id::text FROM live_stream WHERE status = 'live'`)
}

// LiveHasOpenReport reports an open report on the stream (a hold on its recording and comments).
func LiveHasOpenReport(ctx context.Context, tx pgx.Tx, id string) (bool, error) {
	var held bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM report WHERE subject_kind = 'live' AND subject_id = $1 AND status = 'open')
		OR EXISTS (SELECT 1 FROM evidence_hold WHERE subject_kind = 'live' AND subject_id = $1 AND held_until > now())`, id).Scan(&held)
	return held, err
}

// LivePurgeComments deletes comments of streams ended over maxAge ago and not held (7 days, D73).
func LivePurgeComments(ctx context.Context, tx pgx.Tx, maxAge time.Duration, limit int) (int64, error) {
	tag, err := tx.Exec(ctx, livePurgeCommentsSQL, maxAge.Seconds(), limit)
	return tag.RowsAffected(), err
}

const livePurgeCommentsSQL = `DELETE FROM live_comment WHERE id IN (
		SELECT c.id FROM live_comment c JOIN live_stream l ON l.id = c.stream_id
		WHERE l.ended_at < now() - make_interval(secs => $1)
			AND NOT EXISTS (SELECT 1 FROM report r WHERE r.subject_kind = 'live' AND r.subject_id = l.id::text AND r.status = 'open')
			AND NOT EXISTS (SELECT 1 FROM evidence_hold h WHERE h.subject_kind = 'live' AND h.subject_id = l.id::text AND h.held_until > now())
		LIMIT $2)`

// QueueLivePurgeComments queues LivePurgeComments.
func QueueLivePurgeComments(b *pgx.Batch, maxAge time.Duration, limit int) {
	b.Queue(livePurgeCommentsSQL, maxAge.Seconds(), limit)
}

// QueueLiveAnyOpen queues whether any stream is preparing or live, or scheduled with its channel due to open
// (LiveStaleScheduled): every list the reaper works from is empty without one.
func QueueLiveAnyOpen(b *pgx.Batch, out *bool, now time.Time) {
	b.Queue(`SELECT EXISTS (SELECT 1 FROM live_stream WHERE status IN ('preparing', 'live')
		OR (status = 'scheduled' AND scheduled_at <= $1))`, now.Add(liveChannelLead)).
		QueryRow(func(r pgx.Row) error { return r.Scan(out) })
}

// ── Comments ────────────────────────────────────────────────────────────

func InsertLiveComment(ctx context.Context, tx pgx.Tx, streamID, authorID, body string) (string, time.Time, error) {
	var id string
	var at time.Time
	err := tx.QueryRow(ctx, `INSERT INTO live_comment (stream_id, author_id, body) VALUES ($1, $2, $3) RETURNING id, created_at`,
		streamID, authorID, body).Scan(&id, &at)
	if err != nil {
		return "", at, err
	}
	_, err = tx.Exec(ctx, `UPDATE live_stream SET comment_count = comment_count + 1 WHERE id = $1`, streamID)
	return id, at, err
}

// LiveCommentAge is the seconds since the author's latest comment in the
// stream, read on the database clock; nil when they have none.
func LiveCommentAge(ctx context.Context, tx pgx.Tx, streamID, authorID string) (*float64, error) {
	var age *float64
	err := tx.QueryRow(ctx, `SELECT extract(epoch FROM now() - max(created_at))::float8 FROM live_comment WHERE stream_id = $1 AND author_id = $2`,
		streamID, authorID).Scan(&age)
	return age, err
}

// LiveCommentsLastMinute counts the author's comments in the stream in the last minute.
func LiveCommentsLastMinute(ctx context.Context, tx pgx.Tx, streamID, authorID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM live_comment WHERE stream_id = $1 AND author_id = $2 AND created_at > now() - interval '1 minute'`,
		streamID, authorID).Scan(&n)
	return n, err
}

// LiveCommentByID reads one comment with its author.
func LiveCommentByID(ctx context.Context, tx pgx.Tx, id string) (*model.LiveComment, error) {
	var c model.LiveComment
	err := tx.QueryRow(ctx, `SELECT c.id, a.id, a.username, a.display_name, a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false), c.body, c.pinned, c.created_at,
			app_press_verified(a.id), app_buyer_verified(a.id)
		FROM live_comment c JOIN account a ON a.id = c.author_id LEFT JOIN designer_profile d ON d.account_id = a.id WHERE c.id = $1`, id).
		Scan(&c.ID, &c.Author.ID, &c.Author.Username, &c.Author.DisplayName, &c.Author.AvatarURL, &c.Author.IsDesigner, &c.Author.Verified, &c.Body, &c.Pinned, &c.CreatedAt, &c.Author.PressVerified, &c.Author.BuyerVerified)
	return &c, translate(err)
}

// LiveComments lists comments after the one named, oldest first, without
// hidden comments or authors in a block with the viewer.
func LiveComments(ctx context.Context, tx pgx.Tx, viewerID, streamID, after string, limit int) ([]model.LiveComment, error) {
	rows, err := tx.Query(ctx, `SELECT c.id, a.id, a.username, a.display_name, a.avatar_url, (d.id IS NOT NULL AND d.kind = 'designer'), coalesce(d.verified, false),
			c.body, c.pinned, c.created_at, app_press_verified(a.id), app_buyer_verified(a.id)
		FROM live_comment c JOIN account a ON a.id = c.author_id LEFT JOIN designer_profile d ON d.account_id = a.id
		WHERE c.stream_id = $2 AND NOT c.hidden_by_moderation AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked(a.id, $1)
			AND ($3::uuid IS NULL OR (c.created_at, c.id) > (SELECT created_at, id FROM live_comment WHERE id = $3 AND stream_id = $2))
		ORDER BY c.created_at, c.id LIMIT $4`, liveViewerArg(viewerID), streamID, nullIfEmpty(after), limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, func(r pgx.Row) (*model.LiveComment, error) {
		var c model.LiveComment
		return &c, r.Scan(&c.ID, &c.Author.ID, &c.Author.Username, &c.Author.DisplayName, &c.Author.AvatarURL, &c.Author.IsDesigner, &c.Author.Verified,
			&c.Body, &c.Pinned, &c.CreatedAt, &c.Author.PressVerified, &c.Author.BuyerVerified)
	})
}

func nullIfEmpty(s string) any {
	if s == "" {
		return nil
	}
	return s
}

// LivePin pins one visible comment of the stream and unpins the rest.
func LivePin(ctx context.Context, tx pgx.Tx, streamID, commentID string) error {
	var ok bool
	if err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM live_comment WHERE id = $1 AND stream_id = $2 AND NOT hidden_by_moderation)`,
		commentID, streamID).Scan(&ok); err != nil {
		return err
	}
	if !ok {
		return ErrNotFound
	}
	if _, err := tx.Exec(ctx, `UPDATE live_comment SET pinned = false WHERE stream_id = $1 AND pinned AND id <> $2`, streamID, commentID); err != nil {
		return err
	}
	_, err := tx.Exec(ctx, `UPDATE live_comment SET pinned = true WHERE id = $1`, commentID)
	return err
}

// ── Strikes and hosting limits (D85) ────────────────────────────────────

// LiveHostFacts is what decides whether an account may host.
type LiveHostFacts struct {
	AgeBand        string
	SuspendedUntil *time.Time
	Strikes90      int
	Suspended      bool
	Staff          bool
	Deleting       bool
}

// AgeBand is the account's band; an account with none is a minor (D72).
func AgeBand(ctx context.Context, tx pgx.Tx, accountID string) (string, error) {
	var band *string
	if err := tx.QueryRow(ctx, `SELECT age_band FROM account WHERE id = $1`, accountID).Scan(&band); err != nil {
		return "", translate(err)
	}
	if band == nil {
		return "13_17", nil
	}
	return *band, nil
}

// LiveHostFactsOf reads the hosting facts. Strikes are system rows, so they
// are read with row-level security lifted for this one statement.
func LiveHostFactsOf(ctx context.Context, tx pgx.Tx, accountID string) (LiveHostFacts, error) {
	var f LiveHostFacts
	var band *string
	err := Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `SELECT a.age_band, a.live_suspended_until,
				(SELECT count(*) FROM account_strike s WHERE s.account_id = a.id AND s.kind = 'live_cut' AND s.created_at > now() - interval '90 days'),
				a.suspended_at IS NOT NULL, a.is_staff, a.deletion_state = 'deletion_pending'
			FROM account a WHERE a.id = $1`, accountID).Scan(&band, &f.SuspendedUntil, &f.Strikes90, &f.Suspended, &f.Staff, &f.Deleting)
	})
	if err != nil {
		return f, translate(err)
	}
	f.AgeBand = "13_17"
	if band != nil {
		f.AgeBand = *band
	}
	return f, nil
}

// LiveRecordCut records the strike and the 7-day hosting suspension, and
// returns how many cuts the account has in the last 90 days.
func LiveRecordCut(ctx context.Context, tx pgx.Tx, accountID, streamID, reason string) (int, error) {
	TouchAuth(tx, accountID)
	if _, err := tx.Exec(ctx, `INSERT INTO account_strike (account_id, kind, reason, subject_id) VALUES ($1, 'live_cut', $2, $3)`,
		accountID, reason, streamID); err != nil {
		return 0, err
	}
	if _, err := tx.Exec(ctx, `UPDATE account SET live_suspended_until = greatest(coalesce(live_suspended_until, now()), now() + interval '7 days') WHERE id = $1`, accountID); err != nil {
		return 0, err
	}
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM account_strike WHERE account_id = $1 AND kind = 'live_cut' AND created_at > now() - interval '90 days'`, accountID).Scan(&n)
	return n, err
}

// LiveOutageCutsOfHost counts the host's other streams cut as moderation_unreachable in the last 24 hours.
func LiveOutageCutsOfHost(ctx context.Context, tx pgx.Tx, accountID, exceptStreamID string) (int, error) {
	var n int
	err := tx.QueryRow(ctx, `SELECT count(*) FROM live_stream l
		WHERE l.id::text <> $2 AND l.status = 'cut' AND l.cut_reason = 'moderation_unreachable' AND l.ended_at > now() - interval '24 hours'
		AND coalesce((SELECT d.account_id FROM designer_profile d WHERE d.id = l.host_id), l.organiser_id)::text = $1`, accountID, exceptStreamID).Scan(&n)
	return n, err
}

// LiveInsertSystemReport files a staff-review report with no reporter (D85, D86).
func LiveInsertSystemReport(ctx context.Context, tx pgx.Tx, kind, subjectID, reason, text, authorUsername string) error {
	_, err := tx.Exec(ctx, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, detail, source, due_at)
		VALUES (NULL, $1, $2, $3, $4, $5, 'system', now() + interval '24 hours')`,
		kind, subjectID, mustJSON(storedPreview{Text: text, AuthorUsername: &authorUsername}), reason, text)
	return err
}

// ── Replays ─────────────────────────────────────────────────────────────

type NewReplay struct {
	DesignerID string
	Caption    string
	DurationMS int
}

// LiveInsertReplayPost writes the replay post (kind replay, transcoding) and its job.
func LiveInsertReplayPost(ctx context.Context, tx pgx.Tx, n NewReplay, ownerID, sourceKey string) (postID, jobID string, requestID string, err error) {
	if err = tx.QueryRow(ctx, `INSERT INTO post (designer_id, caption, turnaround_days, kind, duration_ms, playback_state)
		VALUES ($1, $2, 14, 'replay', $3, 'processing') RETURNING id`, n.DesignerID, n.Caption, n.DurationMS).Scan(&postID); err != nil {
		return "", "", "", err
	}
	// media_job rows are the system's; the host's request writes this one.
	err = Bypass(ctx, tx, func() error {
		return tx.QueryRow(ctx, `INSERT INTO media_job (owner_id, post_id, source_object_key) VALUES ($1, $2, $3) RETURNING id, request_id`,
			ownerID, postID, sourceKey).Scan(&jobID, &requestID)
	})
	return postID, jobID, requestID, err
}

const replayCols = `p.id, p.kind, a.id, a.username, a.display_name, a.avatar_url, coalesce(dp.verified, false), p.caption, p.style_tags,
	coalesce(p.duration_ms, 0), p.playback_state, p.playback_error_code,
	(SELECT m.hls_prefix FROM post_media m WHERE m.post_id = p.id AND m.kind = 'video' LIMIT 1),
	(SELECT m.poster_object_key FROM post_media m WHERE m.post_id = p.id AND m.kind = 'video' LIMIT 1),
	p.like_count, p.comment_count, p.repost_count, p.save_count, p.share_count, p.view_count,
	EXISTS (SELECT 1 FROM post_like l WHERE l.post_id = p.id AND l.account_id = $1),
	EXISTS (SELECT 1 FROM post_save s WHERE s.post_id = p.id AND s.account_id = $1),
	EXISTS (SELECT 1 FROM repost rp WHERE rp.post_id = p.id AND rp.account_id = $1), p.created_at, p.host_hidden_at IS NOT NULL`

const replayFrom = ` FROM post p JOIN designer_profile dp ON dp.id = p.designer_id JOIN account a ON a.id = dp.account_id`

func scanReplay(r pgx.Row) (*model.ReplayReel, error) {
	var p model.ReplayReel
	err := r.Scan(&p.ID, &p.Kind, &p.Designer.ID, &p.Designer.Username, &p.Designer.DisplayName, &p.Designer.AvatarURL, &p.Designer.Verified,
		&p.Caption, &p.StyleTags, &p.DurationMS, &p.Playback.State, &p.Playback.ErrorCode, &p.Playback.HLSPrefix, &p.Playback.PosterKey,
		&p.LikeCount, &p.CommentCount, &p.RepostCount, &p.SaveCount, &p.ShareCount, &p.ViewCount, &p.Liked, &p.Saved, &p.Reposted, &p.CreatedAt, &p.HostHidden)
	p.Designer.IsDesigner = true
	if p.StyleTags == nil {
		p.StyleTags = []string{}
	}
	return &p, translate(err)
}

// LiveReplayByID reads one replay post; a post that is not ready is for its author only.
func LiveReplayByID(ctx context.Context, tx pgx.Tx, viewerID, postID string) (*model.ReplayReel, error) {
	return scanReplay(tx.QueryRow(ctx, `SELECT `+replayCols+replayFrom+` WHERE p.id = $2 AND p.kind = 'replay'`+pressHeld, liveViewerArg(viewerID), postID))
}

// LiveReplays lists ready replays, newest first, without blocked or suspended hosts.
func LiveReplays(ctx context.Context, tx pgx.Tx, viewerID string, offset, limit int) ([]model.ReplayReel, error) {
	rows, err := tx.Query(ctx, `SELECT `+replayCols+replayFrom+` WHERE p.kind = 'replay' AND p.playback_state = 'ready' AND p.hidden_at IS NULL
			AND a.suspended_at IS NULL AND a.parent_held IS NOT TRUE AND NOT app_blocked(a.id, $1)`+pressHeld+ticketedReplayGate+`
		ORDER BY p.created_at DESC, p.id OFFSET $2 LIMIT $3`, liveViewerArg(viewerID), offset, limit)
	if err != nil {
		return nil, err
	}
	return collect(rows, scanReplay)
}

// LiveReplayState reads the playback state of a stream's replay post and whether its host hid it.
func LiveReplayState(ctx context.Context, tx pgx.Tx, postID string) (state string, hidden bool, err error) {
	err = tx.QueryRow(ctx, `SELECT playback_state, host_hidden_at IS NOT NULL FROM post WHERE id = $1`, postID).Scan(&state, &hidden)
	return state, hidden, translate(err)
}

// LiveOpenOfHost lists a host's streams that are scheduled, preparing or live, by account.
func LiveOpenOfHost(ctx context.Context, tx pgx.Tx, hostAccountID string) ([]string, error) {
	return ids(ctx, tx, `SELECT l.id::text FROM live_stream l LEFT JOIN designer_profile d ON d.id = l.host_id
		WHERE coalesce(d.account_id, l.organiser_id) = $1 AND l.status IN ('scheduled', 'preparing', 'live') ORDER BY l.created_at`, hostAccountID)
}

// OpenSystemReport is the newest open report with no reporter on a subject, or "".
func OpenSystemReport(ctx context.Context, tx pgx.Tx, kind, subjectID string) (string, error) {
	var id string
	err := tx.QueryRow(ctx, `SELECT id::text FROM report WHERE source = 'system' AND status = 'open' AND subject_kind = $1 AND subject_id = $2
		ORDER BY created_at DESC LIMIT 1`, kind, subjectID).Scan(&id)
	if translate(err) == ErrNotFound {
		return "", nil
	}
	return id, err
}

// LiveInsertCutReport files the staff-review report of a stream api/media cut on a frame check: no reporter,
// the stream as subject and its host as the account it belongs to.
func LiveInsertCutReport(ctx context.Context, tx pgx.Tx, streamID, hostAccountID, text, hostUsername string) error {
	_, err := tx.Exec(ctx, `INSERT INTO report (reporter_id, subject_kind, subject_id, subject_preview, reason, detail, source, due_at, subject_account_id)
		VALUES (NULL, 'live', $1, $2, 'other', $3, 'system', now() + interval '24 hours', $4)`,
		streamID, mustJSON(storedPreview{Text: text, AuthorUsername: &hostUsername}), text, hostAccountID)
	return err
}

// SetReplayHidden hides a host's replay from viewers, or shows it again. It reports false for a
// post that is not a replay of a profile the account owns (a designer or an organiser).
func SetReplayHidden(ctx context.Context, tx pgx.Tx, accountID, postID string, hidden bool) (bool, error) {
	tag, err := tx.Exec(ctx, `UPDATE post SET host_hidden_at = CASE WHEN $3 THEN coalesce(host_hidden_at, now()) END
		WHERE id = $1 AND kind = 'replay' AND designer_id IN (SELECT id FROM designer_profile WHERE account_id = $2)`, postID, accountID, hidden)
	return tag.RowsAffected() > 0, err
}

// OwnsProfile reports whether the account owns the creator profile (a designer's, or an organiser's).
func OwnsProfile(ctx context.Context, tx pgx.Tx, accountID, profileID string) (bool, error) {
	var ok bool
	err := tx.QueryRow(ctx, `SELECT EXISTS (SELECT 1 FROM designer_profile WHERE id = $2 AND account_id = $1)`, accountID, profileID).Scan(&ok)
	return ok, err
}
