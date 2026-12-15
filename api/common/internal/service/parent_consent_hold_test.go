package service_test

import (
	"bytes"
	"context"
	"log/slog"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// approvedTeen is a 13 to 17 designer whose parent approved, with a look.
func (g *glue) approvedTeen(t *testing.T, name string) (*service.Principal, string) {
	t.Helper()
	p := g.teen(t, name, name+"-mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, name+"-mum@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	p = g.refresh(t, p)
	if _, err := enableAdultDesigner(g.s, context.Background(), p, strings.ToUpper(name[:1])+name[1:], ""); err != nil {
		t.Fatal(err)
	}
	p = g.refresh(t, p)
	return p, g.post(t, p, name+" look", 1)
}

// Nothing of a held account is shown to anyone: its profile, its looks
// (signed in or not), its comments, its name in a designer's followers or in
// search. The same account shows again once a parent approves it.
func TestAHeldTeenIsShownToNobody(t *testing.T) {
	g := glueSetup(t)
	ada := g.maker(t, "ada")
	sam := g.person(t, "sam")
	adaPost := g.post(t, ada, "ada look", 2)
	kemi, kemiPost := g.approvedTeen(t, "kemi")
	g.postMedia(t, kemiPost)
	g.follow(t, kemi, ada)
	// sam follows kemi, so an adult may find the approved teen at all (D72).
	g.follow(t, sam, kemi)
	g.comment(t, kemi, adaPost, "love this", nil)

	visible := func() map[string]bool {
		t.Helper()
		seen := map[string]bool{}
		st, _ := g.call(t, sam, "GET", "/profiles/"+kemi.Username, nil)
		seen["profile"] = st == 200
		st, _ = g.call(t, sam, "GET", "/posts/"+kemiPost, nil)
		seen["post"] = st == 200
		st, _ = g.call(t, nil, "GET", "/posts/"+kemiPost, nil)
		seen["permalink"] = st == 200
		_, comments := g.call(t, sam, "GET", "/posts/"+adaPost+"/comments", nil)
		seen["comment"] = strings.Contains(stringOf(comments), "love this")
		_, followers := g.call(t, sam, "GET", "/profiles/"+ada.Username+"/followers", nil)
		seen["follower"] = strings.Contains(stringOf(followers), kemi.Username)
		_, found := g.call(t, sam, "GET", "/designers?q=kemi", nil)
		seen["search"] = strings.Contains(stringOf(found), kemi.Username)
		return seen
	}
	for what, ok := range visible() {
		// A 13 to 17 account is private: its permalink needs a sign-in.
		if !ok && what != "permalink" {
			t.Fatalf("an approved teen's %s should show", what)
		}
	}
	// Held again (an account that had the band before the approval existed).
	g.exec(t, `UPDATE account SET parent_consent_state = 'pending' WHERE id = $1`, kemi.AccountID)
	for what, ok := range visible() {
		if ok {
			t.Errorf("a held teen's %s is shown", what)
		}
	}
	g.exec(t, `UPDATE account SET parent_consent_state = 'declined' WHERE id = $1`, kemi.AccountID)
	for what, ok := range visible() {
		if ok {
			t.Errorf("a declined teen's %s is shown", what)
		}
	}
	// No state at all (set by hand) fails closed: hidden, and refused.
	g.exec(t, `UPDATE account SET parent_consent_state = NULL WHERE id = $1`, kemi.AccountID)
	for what, ok := range visible() {
		if ok {
			t.Errorf("a teen with no consent state shows its %s", what)
		}
	}
	if st, body := g.call(t, kemi, "GET", "/feed", nil); st != 403 || glueReason(body) != "parent_consent_pending" {
		t.Fatalf("a teen with no consent state reads the feed: %d %v", st, body)
	}
	g.exec(t, `UPDATE account SET parent_consent_state = 'approved' WHERE id = $1`, kemi.AccountID)
	for what, ok := range visible() {
		if !ok && what != "permalink" {
			t.Errorf("approved again, the teen's %s should show", what)
		}
	}
}

func stringOf(m map[string]any) string {
	var b strings.Builder
	var walk func(any)
	walk = func(v any) {
		switch x := v.(type) {
		case map[string]any:
			for _, e := range x {
				walk(e)
			}
		case []any:
			for _, e := range x {
				walk(e)
			}
		case string:
			b.WriteString(x + " ")
		}
	}
	walk(m)
	return b.String()
}

// After a parent declines, a new link goes only to that parent, and the
// email says they are asked again; another address, from the resend or the
// age step, is refused and needs support.
func TestADeclineCanOnlyBeAskedAgainOfTheParentWhoDeclined(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "tobi", "tobi-mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "tobi-mum@example.com"), "decision": "decline"}); st != 200 || body["state"] != "declined" {
		t.Fatalf("decline: %d %v", st, body)
	}
	g.clock.advance(11 * time.Minute)
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["declined_by"] != "tobi-mum@example.com" {
		t.Fatalf("GET /me names who declined: %v", me["parent_consent"])
	}
	for _, try := range []struct{ method, path string }{{"POST", "/me/parent-consent"}, {"PUT", "/me/age-band"}} {
		body := map[string]any{"parent_email": "tobi-second@example.com", "parent_name": "Parent Name", "band": "13_17", "parent_consent": true}
		if st, out := g.call(t, p, try.method, try.path, body); st != 409 || glueErrCode(out) != "parent_consent_declined" {
			t.Fatalf("%s %s to another address after a decline: %d %v", try.method, try.path, st, out)
		}
	}
	if n := g.mailsTo("tobi-second@example.com"); n != 0 {
		t.Fatalf("another address got %d emails", n)
	}
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["state"] != "declined" {
		t.Fatalf("a refused request changed the state: %v", me["parent_consent"])
	}
	// The parent who declined is asked again, and told so.
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "Tobi-Mum@example.com", "parent_name": "Parent Name"}); st != 200 || consentOf(t, body)["state"] != "pending" {
		t.Fatalf("ask the same parent again: %d %v", st, body)
	}
	g.mail.mu.Lock()
	again := g.mail.sent[len(g.mail.sent)-1]
	g.mail.mu.Unlock()
	if again.To != "tobi-mum@example.com" || !strings.HasPrefix(again.Subject, "Asked again") || !strings.Contains(again.Text, "You declined this account on") {
		t.Fatalf("the parent is not told they are asked again: %q %q", again.Subject, again.Text)
	}
	if !g.refresh(t, p).AwaitingParent() {
		t.Fatal("asked again, the teen is still held")
	}
	// Even back to pending, the lock holds.
	g.clock.advance(11 * time.Minute)
	if st, out := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "tobi-second@example.com", "parent_name": "Parent Name"}); st != 409 || glueErrCode(out) != "parent_consent_declined" {
		t.Fatalf("another address while asked again: %d %v", st, out)
	}
}

// A new link whose email fails leaves the earlier link working, and GET /me
// shows that link, never a dead one, as waiting.
func TestAFailedEmailKeepsTheEarlierLinkWorking(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "dayo", "dayo-mum@example.com")
	first := g.consentLink(t, "dayo-mum@example.com")
	_, before := g.call(t, p, "GET", "/me", nil)

	g.clock.advance(11 * time.Minute)
	g.mail.err = context.DeadlineExceeded
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "dayo-dad@example.com", "parent_name": "Parent Name"}); st != 503 || glueErrCode(body) != "email_unavailable" {
		t.Fatalf("send failure: %d %v", st, body)
	}
	g.mail.err = nil
	_, me := g.call(t, p, "GET", "/me", nil)
	pc := consentOf(t, me)
	if pc["parent_email"] != "dayo-mum@example.com" || pc["expired"] != false || pc["expires_at"] != consentOf(t, before)["expires_at"] {
		t.Fatalf("GET /me after a failed email: %v", pc)
	}
	if st, link := g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": first}); st != 200 || link["state"] != "pending" {
		t.Fatalf("the earlier link after a failed email: %d %v", st, link)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": first, "decision": "approve"}); st != 200 || body["state"] != "approved" {
		t.Fatalf("approve with the earlier link: %d %v", st, body)
	}
}

// A link that was replaced shows as no longer working on GET /me.
func TestAReplacedLinkNeverShowsAsWaiting(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "uche", "uche-mum@example.com")
	g.clock.advance(11 * time.Minute)
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "uche-dad@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("resend: %d %v", st, body)
	}
	// The newest link is closed by hand, as a band change or a lost race would.
	g.exec(t, `UPDATE parent_consent_request SET decision = 'replaced', decided_at = now() WHERE account_id = $1 AND parent_email = 'uche-dad@example.com'`, p.AccountID)
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["expired"] != true {
		t.Fatalf("a dead link shows as waiting: %v", me["parent_consent"])
	}
}

// One account sends one address at most three links a day; another
// account's links never count, so a stranger cannot use up the links a child
// sends their own parent.
func TestOneAccountSendsOneAddressAtMostThreeLinksADay(t *testing.T) {
	g := glueSetup(t)
	for _, name := range []string{"ola", "ngozi", "femi"} {
		g.teen(t, name, "target@example.com")
	}
	if n := g.mailsTo("target@example.com"); n != 3 {
		t.Fatalf("three strangers' links: %d emails", n)
	}
	p := g.signIn(t, "uid-bisi", "bisi@example.com")
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "target@example.com", "parent_name": "Parent Name"}); st != 200 || g.mailsTo("target@example.com") != 4 {
		t.Fatalf("the child's own link after three strangers': %d %v", st, body)
	}
	for i := 2; i <= 3; i++ {
		g.clock.advance(11 * time.Minute)
		if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "target@example.com", "parent_name": "Parent Name"}); st != 200 {
			t.Fatalf("link %d to one address: %d %v", i, st, body)
		}
	}
	g.clock.advance(11 * time.Minute)
	st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "target@example.com", "parent_name": "Parent Name"})
	if st != 429 || glueReason(body) != "parent_consent_daily_limit" || g.mailsTo("target@example.com") != 6 {
		t.Fatalf("a fourth link from one account to one address: %d %v", st, body)
	}
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "other-guardian@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("another address the same day: %d %v", st, body)
	}
	g.clock.advance(25 * time.Hour)
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "target@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("the next day: %d %v", st, body)
	}
}

// A reminder that could not be sent goes out at the next sweep.
func TestAReminderThatFailedIsSentNextSweep(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	g.teen(t, "zara", "zara-mum@example.com")
	g.clock.advance(service.ParentConsentReminder + time.Hour)
	g.mail.err = context.DeadlineExceeded
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	g.mail.err = nil
	if n := g.mailsTo("zara-mum@example.com"); n != 1 {
		t.Fatalf("a failed reminder was counted: %d emails", n)
	}
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if n := g.mailsTo("zara-mum@example.com"); n != 2 {
		t.Fatalf("the reminder is tried again: %d emails", n)
	}
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if n := g.mailsTo("zara-mum@example.com"); n != 2 {
		t.Fatalf("one reminder only: %d emails", n)
	}
}

// The approval token and a device's push token never reach a request log:
// they travel in the body (and the emailed link carries the token in its
// fragment, which a browser never sends), so neither our request line nor
// the load balancer's or the web host's log of the path can hold them.
func TestTheApprovalTokenNeverReachesTheRequestLog(t *testing.T) {
	g := glueSetup(t)
	g.teen(t, "lola", "lola-mum@example.com")
	token := g.consentLink(t, "lola-mum@example.com")
	ada := g.person(t, "ada")

	prev := slog.Default()
	t.Cleanup(func() { slog.SetDefault(prev) })
	var out bytes.Buffer
	slog.SetDefault(slog.New(slog.NewJSONHandler(&out, nil)))
	const device = "fcm-device-token-that-must-not-be-logged-0123456789"
	g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": token})
	g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "maybe"})
	g.call(t, nil, "POST", "/parent-consent/"+token, nil)
	if st, body := g.call(t, ada, "POST", "/me/devices", map[string]any{"token": device, "platform": "ios"}); st != 204 {
		t.Fatalf("register: %d %v", st, body)
	}
	if st, body := g.call(t, ada, "DELETE", "/me/devices", map[string]any{"token": device}); st != 204 {
		t.Fatalf("remove: %d %v", st, body)
	}
	slog.SetDefault(prev)

	logged := out.String()
	for _, secret := range []string{token, device} {
		if strings.Contains(logged, secret) {
			t.Fatalf("a secret reached the log: %s", logged)
		}
	}
	for _, want := range []string{`"route":"POST /api/v1/parent-consent/open"`, `"route":"POST /api/v1/parent-consent/decision"`,
		`"path":"/api/v1/parent-consent/open"`, `"path":"/api/v1/parent-consent/*"`, `"route":"DELETE /api/v1/me/devices"`} {
		if !strings.Contains(logged, want) {
			t.Errorf("the request line lacks %s: %s", want, logged)
		}
	}
	if n := strings.Count(logged, `"msg":"request"`); n != 5 {
		t.Fatalf("read %d request lines, want 5: %s", n, logged)
	}
}

// A link stops deciding once the account is no longer 13 to 17 (support
// changed the band), and an adult answer closes every open link.
func TestALinkDecidesNothingOnceTheBandChanged(t *testing.T) {
	g := glueSetup(t)
	a := g.teen(t, "remi", "remi-mum@example.com")
	tokA := g.consentLink(t, "remi-mum@example.com")
	g.exec(t, `UPDATE account SET age_band = '18_plus', parent_consent_state = NULL WHERE id = $1`, a.AccountID)
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": tokA, "decision": "approve"}); st != 410 || glueErrCode(body) != "consent_link_replaced" {
		t.Fatalf("a link after the band changed: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM account WHERE id = $1 AND parent_consent_state IS NOT NULL`, a.AccountID); n != 0 {
		t.Fatal("a stale link set a parent consent state")
	}

	b := g.teen(t, "kola", "kola-mum@example.com")
	tokB := g.consentLink(t, "kola-mum@example.com")
	// Support reset the band, and the account answers 18 or older.
	g.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, b.AccountID)
	if st, body := g.call(t, b, "PUT", "/me/age-band", map[string]any{"band": "18_plus"}); st != 200 {
		t.Fatalf("adult answer: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1 AND decided_at IS NULL`, b.AccountID); n != 0 {
		t.Fatalf("an adult answer left %d open links", n)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": tokB, "decision": "approve"}); st != 410 {
		t.Fatalf("a closed link after the adult answer: %d %v", st, body)
	}
}

// A 13 to 17 account starts private, and cannot go live.
func TestATeenAccountIsPrivateFromTheAnswer(t *testing.T) {
	g := glueSetup(t)
	kemi := g.teen(t, "tiwa", "tiwa-mum@example.com")
	var private bool
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT is_private FROM account WHERE id = $1`, kemi.AccountID).Scan(&private)
	})
	if !private {
		t.Fatal("a 13 to 17 account was not private")
	}
}
