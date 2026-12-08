package service_test

import (
	"context"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Round 2, the social domains: each defect through the real router and session middleware.

func (g *glue) streamStatus(t *testing.T, id string) string {
	t.Helper()
	var s string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT status FROM live_stream WHERE id = $1`, id).Scan(&s)
	})
	return s
}

func (g *glue) endRequests(t *testing.T) map[string]bool {
	t.Helper()
	out := map[string]bool{}
	for _, m := range g.outbox(t, kafka.EventLiveRequested) {
		if m["action"] == "end" {
			out[m["stream_id"].(string)] = true
		}
	}
	return out
}

// #11: a staff decision on an appeal that suspends the account ends the
// host's live and scheduled streams, and asks the provider to stop the channel.
func TestSecurity2AppealSuspensionEndsTheHostsStreams(t *testing.T) {
	g := glueSetup(t)
	h := holdUpload(t, g.env, time.Now().Add(time.Hour))
	g.exec(t, `UPDATE account SET age_band = '18_plus' WHERE id = $1`, h.designer.AccountID)
	live := g.liveStream(t, h.designer, "live")
	scheduled := g.liveStream(t, h.designer, "scheduled")
	if st, out := g.call(t, h.designer, "POST", "/media/appeals", map[string]any{"appeal_token": h.token}); st != 200 {
		t.Fatalf("appeal: %d %v", st, out)
	}
	report := scalar[string](t, g.env, `SELECT appeal_report_id::text FROM upload_moderation WHERE decision_id = $1`, h.decision)
	staff := g.staff(t)
	g.outbox(t, kafka.EventLiveRequested)
	if st, out := g.act(t, staff, report, map[string]any{"action": "suspend_account"}); st != 200 {
		t.Fatalf("suspend through the appeal: %d %v", st, out)
	}
	if got := scalar[bool](t, g.env, `SELECT suspended_at IS NOT NULL FROM account WHERE id = $1`, h.designer.AccountID); !got {
		t.Fatal("the account was not suspended")
	}
	for name, id := range map[string]string{"live": live, "scheduled": scheduled} {
		if got := g.streamStatus(t, id); got != "ended" {
			t.Errorf("the host's %s stream is %q after the suspension, want ended", name, got)
		}
	}
}

// #11: an account that asks to be deleted airs nothing; the stream ends and the
// channel is asked to stop.
func TestSecurity2DeletionRequestEndsTheHostsStreams(t *testing.T) {
	g := glueSetup(t)
	host := g.maker(t, "host")
	live := g.liveStream(t, host, "live")
	scheduled := g.liveStream(t, host, "scheduled")
	g.outbox(t, kafka.EventLiveRequested)
	if st, out := g.call(t, host, "POST", "/me/deletion", nil); st != 200 {
		t.Fatalf("deletion: %d %v", st, out)
	}
	for name, id := range map[string]string{"live": live, "scheduled": scheduled} {
		if got := g.streamStatus(t, id); got != "ended" {
			t.Errorf("the %s stream is %q after the deletion request, want ended", name, got)
		}
	}
	if asked := g.endRequests(t); !asked[live] {
		t.Errorf("the provider was not asked to end the live stream: %v", asked)
	}
}

// #11: a host flagged for deletion before streams ended with the request has
// them ended when the retention sweep removes or anonymises the account, and
// the streams then go with it.
func TestSecurity2RetentionSweepEndsTheLeavingHostsStreams(t *testing.T) {
	g := glueSetup(t)
	for name, withOrders := range map[string]bool{"purged": false, "anonymised": true} {
		host := g.maker(t, name)
		live := g.liveStream(t, host, "live")
		if withOrders {
			g.withOrder(t, host.AccountID, "delivered")
		}
		g.exec(t, `UPDATE account SET deletion_state = 'deletion_pending', deletion_requested_at = now() - interval '31 days' WHERE id = $1`, host.AccountID)
		g.outbox(t, kafka.EventLiveRequested)
		if err := g.sweeper().Retention(context.Background()); err != nil {
			t.Fatalf("%s: %v", name, err)
		}
		if asked := g.endRequests(t); !asked[live] {
			t.Errorf("%s: the provider was not asked to end the stream of the account that left: %v", name, asked)
		}
		// Anonymised or purged, the host's streams go with the account once ended.
		var left int
		g.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return tx.QueryRow(ctx, `SELECT count(*) FROM live_stream WHERE id = $1`, live).Scan(&left)
		})
		if left != 0 {
			t.Errorf("%s: the stream of the account that left is still stored", name)
		}
	}
}

// #17: a viewer cannot steer the near-me order with their own home to read a
// 13 to 17 or unbanded designer's city: those designers rank as having no location.
func TestSecurity2NearMeDoesNotRankByAMinorsLocation(t *testing.T) {
	g := glueSetup(t)
	viewer := g.person(t, "viewer")
	setHome := func(city, state string) {
		st, out := g.call(t, viewer, "PATCH", "/me", map[string]any{"profile_location": map[string]any{"city": city, "state": state, "country": "NG"}})
		if st != 200 {
			t.Fatalf("home: %d %v", st, out)
		}
	}
	rank := func() []string {
		st, out := g.call(t, viewer, "GET", "/explore?near_me=true", nil)
		if st != 200 {
			t.Fatalf("explore: %d %v", st, out)
		}
		return glueIDs(glueItems(t, out))
	}
	at := func(p *service.Principal, city, state string) {
		g.exec(t, `UPDATE account SET profile_location = jsonb_build_object('city', $2::text, 'state', $3::text, 'country', 'NG') WHERE id = $1`, p.AccountID, city, state)
	}
	abuja, lagos, ibadan := g.maker(t, "abuja"), g.maker(t, "lagos"), g.maker(t, "ibadan")
	at(abuja, "Abuja", "FCT")
	at(lagos, "Lagos", "Lagos")
	at(ibadan, "Ibadan", "Oyo")
	// Oldest to newest: Abuja, Lagos, Ibadan.
	pAbuja, pLagos, pIbadan := g.post(t, abuja, "a", 3), g.post(t, lagos, "b", 2), g.post(t, ibadan, "c", 1)

	// Control: for adults the order does follow the viewer's home.
	setHome("Abuja", "FCT")
	if got := rank(); got[0] != pAbuja {
		t.Fatalf("adults: home Abuja ranks %v, want Abuja first", got)
	}
	setHome("Lagos", "Lagos")
	if got := rank(); got[0] != pLagos {
		t.Fatalf("adults: home Lagos ranks %v, want Lagos first", got)
	}

	// A 13 to 17 designer and an unbanded one rank the same wherever the viewer lives
	// (the viewer follows them, so an adult sees their looks in Explore at all, D72).
	g.follow(t, viewer, abuja)
	g.follow(t, viewer, lagos)
	g.exec(t, `UPDATE account SET age_band = '13_17', parent_consent_state = 'approved' WHERE id = $1`, abuja.AccountID)
	g.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, lagos.AccountID)
	var orders [][]string
	for _, home := range [][2]string{{"Abuja", "FCT"}, {"Lagos", "Lagos"}, {"Ibadan", "Oyo"}} {
		setHome(home[0], home[1])
		orders = append(orders, rank())
	}
	for i, o := range orders[1:] {
		if len(o) != len(orders[0]) {
			t.Fatalf("explore lengths differ: %v %v", o, orders[0])
		}
		same := true
		for j := range o {
			if o[j] != orders[0][j] {
				same = false
			}
		}
		if !same {
			t.Fatalf("the near-me order moves with the viewer's home %d, so it shows where a minor lives: %v vs %v", i+1, o, orders[0])
		}
	}
	if orders[2][0] != pIbadan {
		t.Fatalf("the adult in the viewer's city is first: %v (ibadan %s, abuja %s, lagos %s)", orders[2], pIbadan, pAbuja, pLagos)
	}
}

// #18 and #21: a reply under a thread-top comment by someone the viewer blocked
// is hidden from the list, and cannot be liked or replied to, like the comment itself.
func TestSecurity2ReplyUnderABlockedThreadTopIsHiddenEverywhere(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	post := g.post(t, ada, "ankara dress", 2)
	sam, rita, viewer := g.person(t, "sam"), g.person(t, "rita"), g.person(t, "viewer")
	top := g.comment(t, sam, post, "does it come in my size?", nil)
	reply := g.comment(t, rita, post, "same here", top)
	viewerSees := func() int {
		st, out := g.call(t, viewer, "GET", "/posts/"+post+"/comments", nil)
		if st != 200 {
			t.Fatalf("comments: %d %v", st, out)
		}
		return len(glueItems(t, out))
	}
	if n := viewerSees(); n != 2 {
		t.Fatalf("before the block the viewer sees %d comments, want 2", n)
	}
	g.blockPair(t, viewer, sam)
	if n := viewerSees(); n != 0 {
		t.Errorf("a reply under a blocked author's comment is listed (%d comments)", n)
	}
	if st, _ := g.call(t, viewer, "POST", "/comments/"+reply+"/like", nil); st != 404 {
		t.Errorf("liking a reply under a blocked thread top: %d, want 404", st)
	}
	if st, _ := g.call(t, viewer, "POST", "/posts/"+post+"/comments", map[string]any{"body": "me too", "parent_id": reply}); st != 404 {
		t.Errorf("replying under a blocked thread top: %d, want 404", st)
	}
	// Someone who did not block sam still sees and likes the thread.
	if st, _ := g.call(t, rita, "POST", "/comments/"+reply+"/like", nil); st != 200 {
		t.Errorf("an unaffected viewer likes the reply: %d", st)
	}
}
