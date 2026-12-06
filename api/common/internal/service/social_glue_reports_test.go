package service_test

import (
	"context"
	"fmt"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

func TestReportValidationAndEveryReportableSubject(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	rita := g.person(t, "rita") // reporter
	sam := g.person(t, "sam")   // a follower of ada, to see followers-only stories
	g.follow(t, sam, ada)
	post := g.post(t, ada, "ankara dress", 2)

	report := func(kind, id, reason string) (int, map[string]any) {
		return g.call(t, rita, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": reason})
	}

	// Validation.
	for name, body := range map[string]map[string]any{
		"no subject":                      {"subject_kind": "post", "reason": "spam"},
		"unknown kind":                    {"subject_kind": "dm", "subject_id": post, "reason": "spam"},
		"an upload is filed by an appeal": {"subject_kind": "upload", "subject_id": post, "reason": "spam"},
		"unknown reason":                  {"subject_kind": "post", "subject_id": post, "reason": "rude"},
		"misleading_ad on a post":         {"subject_kind": "post", "subject_id": post, "reason": "misleading_ad"},
		"note over 500":                   {"subject_kind": "post", "subject_id": post, "reason": "spam", "detail": strings.Repeat("x", 501)},
	} {
		if st, b := g.call(t, rita, "POST", "/reports", body); st != 422 || glueErrCode(b) != "validation_failed" {
			t.Fatalf("%s: %d %v", name, st, b)
		}
	}
	if st, _ := g.call(t, nil, "POST", "/reports", map[string]any{"subject_kind": "post", "subject_id": post, "reason": "spam"}); st != 401 {
		t.Fatalf("no session: %d", st)
	}

	// A post, a Reel and a comment.
	st, rep := report("post", post, "counterfeit")
	if st != 201 || rep["status"] != "open" || rep["source"] != "user" || rep["subject_kind"] != "post" {
		t.Fatalf("post report: %d %v", st, rep)
	}
	due, _ := time.Parse(time.RFC3339Nano, rep["due_at"].(string))
	if d := time.Until(due); d < 23*time.Hour || d > 24*time.Hour+time.Minute {
		t.Fatalf("a counterfeit report is due in 24 hours: %v", d)
	}
	reelID := g.post(t, ada, "ada reel", 1)
	g.reel(t, reelID, "ready")
	if st, rep = report("reel", reelID, "spam"); st != 201 {
		t.Fatalf("reel: %d %v", st, rep)
	}
	if st, _ = report("reel", post, "spam"); st != 404 {
		t.Fatalf("a look is not a Reel: %d", st)
	}
	if st, _ = g.call(t, g.person(t, "r2"), "POST", "/reports", map[string]any{"subject_kind": "reel", "subject_id": g.post(t, ada, "plain", 1), "reason": "spam"}); st != 404 {
		t.Fatalf("reel kind on a plain look: %d", st)
	}
	cm, err := g.s.AddComment(context.Background(), sam, post, "love this", nil)
	if err != nil {
		t.Fatal(err)
	}
	if st, rep = report("comment", cm.ID, "harassment"); st != 201 {
		t.Fatalf("comment: %d %v", st, rep)
	}

	// An account by username or id lands on one canonical subject; never your own.
	if st, rep = report("account", ada.Username, "impersonation"); st != 201 || rep["subject_id"] != ada.AccountID {
		t.Fatalf("account: %d %v", st, rep)
	}
	if st, rep = report("account", ada.AccountID, "impersonation"); st != 201 || rep["subject_id"] != ada.AccountID {
		t.Fatalf("same account by id: %d %v", st, rep)
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE reporter_id = $1 AND subject_kind = 'account'`, rita.AccountID); n != 1 {
		t.Fatalf("a second report on the same subject adds nothing: %d rows", n)
	}
	if st, b := g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "account", "subject_id": ada.Username, "reason": "spam"}); st != 422 {
		t.Fatalf("reporting yourself: %d %v", st, b)
	}
	if st, b := g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "post", "subject_id": post, "reason": "spam"}); st != 422 {
		t.Fatalf("reporting your own look: %d %v", st, b)
	}
	if st, _ = report("account", "no.such.person", "spam"); st != 404 {
		t.Fatalf("missing account: %d", st)
	}

	// Review targets follow the reason (D86).
	for reason, want := range map[string]time.Duration{"minor_safety": time.Hour, "scam": 4 * time.Hour, "impersonation": 4 * time.Hour, "harassment": 24 * time.Hour} {
		who := g.person(t, "due"+reason[:4])
		_, r := g.call(t, who, "POST", "/reports", map[string]any{"subject_kind": "post", "subject_id": post, "reason": reason})
		at, _ := time.Parse(time.RFC3339Nano, r["due_at"].(string))
		if d := time.Until(at); d < want-time.Minute || d > want+time.Minute {
			t.Fatalf("%s is due in %v, got %v", reason, want, d)
		}
	}

	// Stories: followers-only needs a follow, expired, hidden and blocked are not found.
	followersOnly, _ := g.story(t, ada, "followers", 20)
	everyone, _ := g.story(t, ada, "everyone", 20)
	expired, _ := g.story(t, ada, "everyone", -1)
	hiddenStory, _ := g.story(t, ada, "everyone", 20)
	g.exec(t, `UPDATE story_item SET hidden_by_moderation = true WHERE id = $1`, hiddenStory)
	if st, _ = report("story", followersOnly, "spam"); st != 404 {
		t.Fatalf("a followers-only story the reporter cannot see: %d", st)
	}
	if st, _ = g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "story", "subject_id": followersOnly, "reason": "spam"}); st != 201 {
		t.Fatalf("a follower reports it: %d", st)
	}
	if st, _ = report("story", everyone, "spam"); st != 201 {
		t.Fatalf("an everyone story: %d", st)
	}
	for name, id := range map[string]string{"expired": expired, "hidden": hiddenStory, "unknown": "5f3b3c1e-0000-4000-8000-000000000002"} {
		if st, _ = report("story", id, "spam"); st != 404 {
			t.Fatalf("%s story: %d", name, st)
		}
	}

	// Live: a stream, a chat message, and not one that is not on air.
	stream := g.liveStream(t, ada, "live")
	chat := g.liveComment(t, stream, sam, "buy from my page")
	if st, rep = report("live", stream, "scam"); st != 201 {
		t.Fatalf("live: %d %v", st, rep)
	}
	if st, rep = report("live", "live_comment:"+chat, "spam"); st != 201 || rep["subject_id"] != "live_comment:"+chat {
		t.Fatalf("live comment: %d %v", st, rep)
	}
	if st, _ = report("live", g.liveStream(t, g.maker(t, "preparer"), "preparing"), "spam"); st != 404 {
		t.Fatalf("a stream that is not on air: %d", st)
	}
	if st, _ = report("live", "live_comment:nope", "spam"); st != 404 {
		t.Fatalf("bad live comment id: %d", st)
	}

	// Events: published only.
	if st, rep = report("event", g.event(t, ada, "published"), "scam"); st != 201 {
		t.Fatalf("event: %d %v", st, rep)
	}
	if st, _ = report("event", g.event(t, ada, "draft"), "scam"); st != 404 {
		t.Fatalf("a draft event: %d", st)
	}

	// Ads: a serving campaign by campaign or creative id; never a draft or your own.
	campaign, creative := g.campaign(t, ada, post, "active")
	if st, rep = report("ad", creative, "misleading_ad"); st != 201 || rep["subject_id"] != campaign {
		t.Fatalf("ad by creative id resolves to the campaign: %d %v", st, rep)
	}
	draft, _ := g.campaign(t, g.maker(t, "drafter"), g.post(t, g.maker(t, "x2"), "p", 1), "draft")
	if st, _ = report("ad", draft, "misleading_ad"); st != 404 {
		t.Fatalf("a draft campaign: %d", st)
	}
	if st, _ = g.call(t, ada, "POST", "/reports", map[string]any{"subject_kind": "ad", "subject_id": campaign, "reason": "spam"}); st != 404 {
		t.Fatalf("an advertiser reporting their own ad: %d", st)
	}
	g.s.ServeCampaign = func(_ context.Context, viewer, serve string) (string, error) {
		if serve == "serve.token.1" {
			return campaign, nil
		}
		return "", fmt.Errorf("unknown serve")
	}
	if st, rep = g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "ad", "subject_id": "serve.token.1", "reason": "other"}); st != 201 || rep["subject_id"] != campaign {
		t.Fatalf("a serve id resolves through the ads domain: %d %v", st, rep)
	}
	if st, _ = report("ad", "serve.token.unknown", "other"); st != 404 {
		t.Fatalf("unknown serve: %d", st)
	}

	// Messages and conversations: members only, never a deleted message.
	conv, msgs := g.conversation(t, "direct", []*service.Principal{ada, rita}, 4)
	_ = conv
	if st, rep = report("message", msgs[0], "harassment"); st != 201 {
		t.Fatalf("message: %d %v", st, rep)
	}
	if st, _ = g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "message", "subject_id": msgs[0], "reason": "harassment"}); st != 404 {
		t.Fatalf("a non-member reporting a message: %d", st)
	}
	g.exec(t, `UPDATE message SET deleted_at = now(), body = NULL WHERE id = $1`, msgs[2])
	if st, _ = report("message", msgs[2], "harassment"); st != 404 {
		t.Fatalf("a deleted message: %d", st)
	}
	if st, rep = report("conversation", conv, "harassment"); st != 201 {
		t.Fatalf("conversation: %d %v", st, rep)
	}
	if st, _ = g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "conversation", "subject_id": conv, "reason": "harassment"}); st != 404 {
		t.Fatalf("a non-member reporting a conversation: %d", st)
	}

	// A block hides the subject: blocked either way is not_found.
	g.call(t, rita, "POST", "/blocks/"+ada.Username, nil)
	for kind, id := range map[string]string{"post": post, "story": everyone, "event": g.event(t, ada, "published"), "live": stream} {
		other := g.person(t, "o"+kind)
		g.call(t, other, "POST", "/blocks/"+ada.Username, nil)
		if st, _ := g.call(t, other, "POST", "/reports", map[string]any{"subject_kind": kind, "subject_id": id, "reason": "spam"}); st != 404 {
			t.Fatalf("a blocked %s must be not_found: %d", kind, st)
		}
	}

	// Reports never appear to accounts: row-level security shows the reporter only their own.
	g.asAccount(t, sam, func(ctx context.Context, tx pgx.Tx) error {
		var n int
		if err := tx.QueryRow(ctx, `SELECT count(*) FROM report WHERE reporter_id <> $1 OR reporter_id IS NULL`, sam.AccountID).Scan(&n); err != nil {
			return err
		}
		if n != 0 {
			t.Errorf("an account sees %d reports that are not its own", n)
		}
		return nil
	})
}
