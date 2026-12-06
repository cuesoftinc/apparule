package service_test

import (
	"context"
	"fmt"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The other domains' rows, written straight into their tables, so the report
// subjects and staff actions of this domain are exercised against the real schema.

func (g *glue) story(t *testing.T, author *service.Principal, audience string, hoursLeft float64) (id, key string) {
	t.Helper()
	key = fmt.Sprintf("apparule/test/media/stories/%s-%d.jpg", author.Username, len(g.store.objects))
	g.store.objects[key] = []byte("story-bytes:" + key)
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO story_item (author_id, object_key, poster_object_key, kind, width, height, duration_ms, audience, text_overlay, expires_at, created_at)
			VALUES ($1, $2, NULL, 'photo', 1080, 1920, NULL, $3, 'Fitting day', now() + make_interval(secs => $4), now() + make_interval(secs => $4) - interval '23 hours') RETURNING id::text`,
			author.AccountID, key, audience, hoursLeft*3600).Scan(&id)
	})
	return id, key
}

func (g *glue) liveStream(t *testing.T, host *service.Principal, status string) string {
	t.Helper()
	var id string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO live_stream (host_id, title, status, started_at, ended_at, ended_reason)
			VALUES ($1, 'Ankara Fittings Live', $2::text, now(), CASE WHEN $2::text = 'ended' THEN now() END, CASE WHEN $2::text = 'ended' THEN 'host' END)
			RETURNING id::text`, *host.DesignerID, status).Scan(&id)
	})
	return id
}

func (g *glue) liveComment(t *testing.T, stream string, author *service.Principal, body string) string {
	t.Helper()
	var id string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO live_comment (stream_id, author_id, body) VALUES ($1, $2, $3) RETURNING id::text`,
			stream, author.AccountID, body).Scan(&id)
	})
	return id
}

func (g *glue) event(t *testing.T, host *service.Principal, status string) string {
	t.Helper()
	var id string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `INSERT INTO event (host_id, created_by, kind, title, starts_at, ends_at, timezone, online, status)
			VALUES ($1, $2, 'runway_show', 'Aso Oke Runway', now() + interval '2 days', now() + interval '2 days 2 hours', 'Africa/Lagos', true, $3)
			RETURNING id::text`, *host.DesignerID, host.AccountID, status).Scan(&id)
	})
	return id
}

func (g *glue) campaign(t *testing.T, advertiser *service.Principal, post, status string) (campaign, creative string) {
	t.Helper()
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		if err := tx.QueryRow(ctx, `INSERT INTO ad_campaign (designer_id, account_id, name, placements, audience, currency, budget_minor, cpm_feed_minor, starts_at, ends_at, status)
			VALUES ($1, $2, 'Ankara boost', ARRAY['feed'], '{}', 'NGN', 1000000, 250000, now() - interval '1 day', now() + interval '5 days', $3) RETURNING id::text`,
			*advertiser.DesignerID, advertiser.AccountID, status).Scan(&campaign); err != nil {
			return err
		}
		return tx.QueryRow(ctx, `INSERT INTO ad_creative (campaign_id, kind, post_id, review_state) VALUES ($1, 'promoted_post', $2, 'approved') RETURNING id::text`,
			campaign, post).Scan(&creative)
	})
	return campaign, creative
}

// conversation writes a direct or group thread and n messages by the members in
// turn, oldest first, returning the message ids.
func (g *glue) conversation(t *testing.T, kind string, members []*service.Principal, n int) (conv string, msgs []string) {
	t.Helper()
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var directKey any
		if kind == "direct" {
			a, b := members[0].AccountID, members[1].AccountID
			if a > b {
				a, b = b, a
			}
			directKey = a + ":" + b
		}
		if err := tx.QueryRow(ctx, `INSERT INTO conversation (kind, title, created_by, direct_key) VALUES ($1, CASE WHEN $1 = 'group' THEN 'Atelier Fans' END, $2, $3) RETURNING id::text`,
			kind, members[0].AccountID, directKey).Scan(&conv); err != nil {
			return err
		}
		for i, m := range members {
			role := "member"
			if i == 0 {
				role = "owner"
			}
			if _, err := tx.Exec(ctx, `INSERT INTO conversation_member (conversation_id, account_id, role, joined_at) VALUES ($1, $2, $3, now() - make_interval(secs => $4))`,
				conv, m.AccountID, role, float64((n+1)*60)); err != nil {
				return err
			}
		}
		for i := 0; i < n; i++ {
			var id string
			if err := tx.QueryRow(ctx, `INSERT INTO message (conversation_id, sender_id, kind, body, created_at)
				VALUES ($1, $2, 'text', $3, now() - make_interval(secs => $4)) RETURNING id::text`,
				conv, members[i%len(members)].AccountID, fmt.Sprintf("line %02d", i), float64((n-i)*60)).Scan(&id); err != nil {
				return err
			}
			msgs = append(msgs, id)
		}
		return nil
	})
	return conv, msgs
}
