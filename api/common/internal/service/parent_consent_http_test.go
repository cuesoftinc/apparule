package service_test

import (
	"context"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/handler"
	"github.com/cuesoftinc/apparule/api/common/internal/router"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// The token rides in the link's fragment, which no browser sends to a server.
var consentLinkRE = regexp.MustCompile(`/parent-consent#([A-Za-z0-9_-]+)`)

// consentLink is the token in the newest email to address.
func (g *glue) consentLink(t *testing.T, address string) string {
	t.Helper()
	g.mail.mu.Lock()
	defer g.mail.mu.Unlock()
	for i := len(g.mail.sent) - 1; i >= 0; i-- {
		if m := g.mail.sent[i]; m.To == address {
			got := consentLinkRE.FindStringSubmatch(m.Text)
			if got == nil {
				t.Fatalf("no link in %q", m.Text)
			}
			if !strings.Contains(m.HTML, got[0]) {
				t.Fatalf("the HTML part does not carry the link: %q", m.HTML)
			}
			return got[1]
		}
	}
	t.Fatalf("nothing was emailed to %s", address)
	return ""
}

func (g *glue) mailsTo(address string) (n int) {
	g.mail.mu.Lock()
	defer g.mail.mu.Unlock()
	for _, m := range g.mail.sent {
		if m.To == address {
			n++
		}
	}
	return n
}

func glueReason(m map[string]any) string {
	if e, ok := m["error"].(map[string]any); ok {
		if d, ok := e["details"].(map[string]any); ok {
			s, _ := d["reason"].(string)
			return s
		}
	}
	return ""
}

func consentOf(t *testing.T, me map[string]any) map[string]any {
	t.Helper()
	pc, ok := me["parent_consent"].(map[string]any)
	if !ok {
		t.Fatalf("no parent_consent on GET /me: %v", me["parent_consent"])
	}
	return pc
}

// teen signs in and answers the age step as 13 to 17 with parent's address.
func (g *glue) teen(t *testing.T, name, parent string) *service.Principal {
	t.Helper()
	p := g.signIn(t, "uid-"+name, name+"@example.com")
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": parent, "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("age band: %d %v", st, body)
	}
	return g.refresh(t, p)
}

func TestAgeStepEmailsTheParentAndHoldsTheTeenUntilApproved(t *testing.T) {
	g := glueSetup(t)
	g.s.Config.WebURL = "https://apparule.test"
	p := g.signIn(t, "uid-tolu", "tolu@example.com")

	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "Tolu@Example.com", "parent_name": "Parent Name"}); st != 422 || glueErrCode(body) != "parent_email_own" {
		t.Fatalf("the teen's own address is refused: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "not an address", "parent_name": "Parent Name"}); st != 422 || glueErrCode(body) != "validation_failed" {
		t.Fatalf("a malformed address: %d %v", st, body)
	}
	if n := g.mail.count(); n != 0 {
		t.Fatalf("a refused answer emailed %d", n)
	}
	st, me := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": " Mum@Example.com ", "parent_name": "Parent Name"})
	if st != 200 {
		t.Fatalf("age band: %d %v", st, me)
	}
	pc := consentOf(t, me)
	if pc["state"] != "pending" || pc["parent_email"] != "mum@example.com" || pc["sent_at"] == nil || pc["expires_at"] == nil || pc["expired"] != false {
		t.Fatalf("pending consent: %v", pc)
	}
	if g.mailsTo("mum@example.com") != 1 {
		t.Fatalf("the parent got %d emails", g.mailsTo("mum@example.com"))
	}
	g.mail.mu.Lock()
	sent := g.mail.sent[len(g.mail.sent)-1]
	g.mail.mu.Unlock()
	if !strings.Contains(strings.ToLower(sent.Subject), "approve") || !strings.Contains(sent.Text, "Apparule") || !strings.Contains(sent.Text, "https://apparule.test/parent-consent#") {
		t.Fatalf("email: %q %q", sent.Subject, sent.Text)
	}
	// A retried answer inside ten minutes sends nothing new.
	if st, _ := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "mum@example.com", "parent_name": "Parent Name"}); st != 200 || g.mailsTo("mum@example.com") != 1 {
		t.Fatalf("a retry: %d, %d emails", st, g.mailsTo("mum@example.com"))
	}
	token := g.consentLink(t, "mum@example.com")
	p = g.refresh(t, p)
	if !p.AwaitingParent() {
		t.Fatal("a teen waits for the parent")
	}

	// Held: every route but the Parent Approval screen's refuses, reads too.
	ada := g.person(t, "ada")
	held := 0
	for _, pattern := range router.Routes(&handler.Handlers{}) {
		if router.ParentOpen(pattern) {
			continue
		}
		method, path, _ := strings.Cut(pattern, " ")
		path = regexp.MustCompile(`\{[a-z_]+\}`).ReplaceAllStringFunc(path, func(string) string { return uuid.NewString() })
		st, body := g.call(t, p, method, strings.TrimPrefix(path, "/api/v1"), map[string]any{})
		if st != 403 || glueReason(body) != "parent_consent_pending" {
			t.Errorf("%s for a waiting teen: %d %v", pattern, st, body)
		}
		held++
	}
	if held < 150 {
		t.Fatalf("only %d held routes were tried", held)
	}
	for _, read := range []string{"/feed", "/explore", "/profiles/" + ada.Username, "/inbox"} {
		if st, body := g.call(t, p, "GET", read, nil); st != 403 || glueReason(body) != "parent_consent_pending" {
			t.Fatalf("GET %s for a waiting teen: %d %v", read, st, body)
		}
	}
	// The screen's own calls stay open, the notices too (only the parent
	// approval kinds: TestParentConsentNoticesListForAHeldAndAnApprovedTeen).
	if st, body := g.call(t, p, "GET", "/notifications", nil); st != 200 || len(glueItems(t, body)) != 0 {
		t.Fatalf("GET /notifications for a waiting teen: %d %v", st, body)
	}
	if st, me := g.call(t, p, "GET", "/me", nil); st != 200 || consentOf(t, me)["state"] != "pending" {
		t.Fatalf("GET /me: %d %v", st, me)
	}
	if st, body := g.call(t, p, "POST", "/me/devices", map[string]any{"token": "fcm-teen", "platform": "ios"}); st == 403 {
		t.Fatalf("a waiting teen keeps the push that tells them the answer: %d %v", st, body)
	}
	if st, body := g.call(t, p, "POST", "/conversations", map[string]any{"member_ids": []string{ada.AccountID}, "body": "hi"}); st != 403 || glueReason(body) != "parent_consent_pending" {
		t.Fatalf("messaging: %d %v", st, body)
	}

	// The parent's page needs no session and names who asked.
	st, link := g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": token})
	child, _ := link["child"].(map[string]any)
	product, _ := link["product"].(map[string]any)
	if st != 200 || link["state"] != "pending" || child["username"] != p.Username || product["name"] != "Apparule" || len(link["allows"].([]any)) == 0 {
		t.Fatalf("parent's page: %d %v", st, link)
	}
	// The teen's own session can neither read nor answer it.
	if st, body := g.call(t, p, "POST", "/parent-consent/open", map[string]any{"token": token}); st != 403 || glueReason(body) != "consent_self" {
		t.Fatalf("the teen reads their own link: %d %v", st, body)
	}
	if st, body := g.call(t, p, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 403 || glueReason(body) != "consent_self" {
		t.Fatalf("the teen approves themselves: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "maybe"}); st != 422 {
		t.Fatalf("an unknown decision: %d %v", st, body)
	}
	if g.refresh(t, p).AwaitingParent() != true {
		t.Fatal("nothing has been approved yet")
	}

	// The parent approves once; a signed-in adult may answer too.
	if st, body := g.call(t, ada, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 200 || body["state"] != "approved" {
		t.Fatalf("approve: %d %v", st, body)
	}
	if st, me := g.call(t, p, "GET", "/me", nil); st != 200 || consentOf(t, me)["state"] != "approved" {
		t.Fatalf("GET /me after approval: %v", me["parent_consent"])
	}
	if g.refresh(t, p).AwaitingParent() {
		t.Fatal("an approved teen no longer waits")
	}
	if st, body := g.call(t, p, "POST", "/conversations", map[string]any{"member_ids": []string{ada.AccountID}, "body": "hi"}); glueReason(body) == "parent_consent_pending" {
		t.Fatalf("an approved teen is still held: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'parent_consent_approved'`, p.AccountID); n != 1 {
		t.Fatalf("the teen is told: %d", n)
	}
	// Replay: the link decides once.
	for _, d := range []string{"approve", "decline"} {
		if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": d}); st != 409 || glueErrCode(body) != "consent_already_decided" {
			t.Fatalf("replayed %s: %d %v", d, st, body)
		}
	}
	if st, link := g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": token}); st != 200 || link["state"] != "approved" {
		t.Fatalf("a used link reads its answer: %d %v", st, link)
	}
	// An approved account needs no new link, and answering again keeps the approval.
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "dad@example.com", "parent_name": "Parent Name"}); st != 409 || glueErrCode(body) != "parent_consent_not_needed" {
		t.Fatalf("resend after approval: %d %v", st, body)
	}
	if st, _ := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "dad@example.com", "parent_name": "Parent Name"}); st != 200 || g.refresh(t, p).AwaitingParent() || g.mailsTo("dad@example.com") != 0 {
		t.Fatalf("a repeated answer reopened the approval: %d", st)
	}
}

func TestParentConsentLinksCannotBeForgedOrCrossed(t *testing.T) {
	g := glueSetup(t)
	a := g.teen(t, "kemi", "kemi-mum@example.com")
	b := g.teen(t, "bayo", "bayo-dad@example.com")
	tokA := g.consentLink(t, "kemi-mum@example.com")

	id, exp, err := auth.OpenConsentLink(g.s.Config.Auth.SessionSecret, tokA)
	if err != nil {
		t.Fatal(err)
	}
	otherSecret, _ := auth.SignConsentLink("not-the-server-secret", id, exp)
	unknownID, _ := auth.SignConsentLink(g.s.Config.Auth.SessionSecret, uuid.NewString(), exp)
	laterExp, _ := auth.SignConsentLink(g.s.Config.Auth.SessionSecret, id, exp.Add(30*24*time.Hour))
	flipped := []byte(tokA)
	flipped[len(flipped)-3] ^= 'A' ^ 'B'
	for name, tok := range map[string]string{
		"another secret": otherSecret, "a request that does not exist": unknownID,
		"an expiry the server never set": laterExp, "a changed character": string(flipped), "garbage": "abc",
	} {
		for _, call := range []struct {
			path string
			body any
		}{{"/parent-consent/open", map[string]any{"token": tok}}, {"/parent-consent/decision", map[string]any{"token": tok, "decision": "approve"}}} {
			if st, body := g.call(t, nil, "POST", call.path, call.body); st != 404 {
				t.Errorf("%s %s: %d %v", call.path, name, st, body)
			}
		}
	}
	if g.refresh(t, a).AwaitingParent() != true || g.refresh(t, b).AwaitingParent() != true {
		t.Fatal("a forged link approved someone")
	}
	// One account's link approves that account only.
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": tokA, "decision": "approve"}); st != 200 || body["child"].(map[string]any)["username"] != a.Username {
		t.Fatalf("approve A: %d %v", st, body)
	}
	if g.refresh(t, a).AwaitingParent() || !g.refresh(t, b).AwaitingParent() {
		t.Fatal("A's link must decide A and nobody else")
	}
}

func TestParentConsentResendReminderExpiryAndDecline(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	p := g.teen(t, "ife", "ife-mum@example.com")
	first := g.consentLink(t, "ife-mum@example.com")

	// A new link inside ten minutes is refused; after it, the old link is replaced.
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "ife-aunt@example.com", "parent_name": "Parent Name"}); st != 429 {
		t.Fatalf("too soon: %d %v", st, body)
	}
	g.clock.advance(11 * time.Minute)
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "ife-aunt@example.com", "parent_name": "Parent Name"}); st != 200 || consentOf(t, body)["parent_email"] != "ife-aunt@example.com" {
		t.Fatalf("resend: %d %v", st, body)
	}
	second := g.consentLink(t, "ife-aunt@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": first, "decision": "approve"}); st != 410 || glueErrCode(body) != "consent_link_replaced" {
		t.Fatalf("a replaced link: %d %v", st, body)
	}
	if !g.refresh(t, p).AwaitingParent() {
		t.Fatal("a replaced link approved the account")
	}

	// Three days on, one reminder carries the same link; a second sweep sends none.
	g.clock.advance(service.ParentConsentReminder + time.Hour)
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if n := g.mailsTo("ife-aunt@example.com"); n != 2 {
		t.Fatalf("one link and one reminder, got %d emails", n)
	}
	if again := g.consentLink(t, "ife-aunt@example.com"); again != second {
		t.Fatal("the reminder must carry the same link")
	}

	// At a week the link expires: it decides nothing, and the teen is told.
	g.clock.advance(service.ParentConsentTTL)
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": second, "decision": "approve"}); st != 410 || glueErrCode(body) != "consent_link_expired" {
		t.Fatalf("an expired link before the sweep: %d %v", st, body)
	}
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if st, link := g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": second}); st != 200 || link["state"] != "expired" {
		t.Fatalf("an expired link reads expired: %d %v", st, link)
	}
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["expired"] != true || consentOf(t, me)["state"] != "pending" {
		t.Fatalf("GET /me after expiry: %v", me["parent_consent"])
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'parent_consent_expired'`, p.AccountID); n != 1 {
		t.Fatalf("expiry notice: %d", n)
	}
	if !g.refresh(t, p).AwaitingParent() {
		t.Fatal("an expired link approved nothing")
	}

	// A fresh link the parent declines: the teen stays held.
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "ife-mum@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("send again: %d %v", st, body)
	}
	third := g.consentLink(t, "ife-mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": third, "decision": "decline"}); st != 200 || body["state"] != "declined" {
		t.Fatalf("decline: %d %v", st, body)
	}
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["state"] != "declined" {
		t.Fatalf("GET /me after decline: %v", me["parent_consent"])
	}
	for _, call := range [][2]string{{"POST", "/posts"}, {"GET", "/feed"}} {
		if st, body := g.call(t, p, call[0], call[1], map[string]any{}); st != 403 || glueReason(body) != "parent_consent_pending" {
			t.Fatalf("a declined teen %s %s: %d %v", call[0], call[1], st, body)
		}
	}
}

func TestAnUnsentParentEmailLeavesNothingToApprove(t *testing.T) {
	g := glueSetup(t)
	p := g.signIn(t, "uid-sade", "sade@example.com")
	g.mail.err = context.DeadlineExceeded
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "sade-mum@example.com", "parent_name": "Parent Name"}); st != 503 || glueErrCode(body) != "email_unavailable" {
		t.Fatalf("send failure: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1`, p.AccountID); n != 0 {
		t.Fatalf("an unsent request was kept: %d", n)
	}
	if !g.refresh(t, p).AwaitingParent() {
		t.Fatal("the teen waits even when the email failed")
	}
	g.mail.err = nil
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "sade-mum@example.com", "parent_name": "Parent Name"}); st != 200 || g.mailsTo("sade-mum@example.com") != 1 {
		t.Fatalf("retry after failure: %d %v", st, body)
	}
}

// An approval stores the terms and privacy versions the account had accepted
// when the parent decided, and GET /me names them.
func TestParentApprovalKeepsTheDocumentVersions(t *testing.T) {
	g := glueSetup(t)
	teen := g.teen(t, "tola", "mum@example.com")
	ctx := context.Background()
	for _, d := range []string{"tos", "privacy"} {
		if _, err := g.s.RecordConsent(ctx, teen, d, "2026-07"); err != nil {
			t.Fatal(err)
		}
	}
	if _, err := g.s.RecordConsent(ctx, teen, "privacy", "2026-12"); err != nil {
		t.Fatal(err)
	}
	token := g.consentLink(t, "mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	_, me := g.call(t, teen, "GET", "/me", nil)
	versions, _ := consentOf(t, me)["agreed_versions"].(map[string]any)
	if versions["tos"] != "2026-07" || versions["privacy"] != "2026-12" {
		t.Fatalf("agreed_versions = %v, want tos 2026-07 and privacy 2026-12", versions)
	}
}
