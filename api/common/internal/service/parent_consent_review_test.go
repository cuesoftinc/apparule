package service_test

import (
	"context"
	"strings"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/auth"
	"github.com/cuesoftinc/apparule/api/common/internal/mail"
	"github.com/cuesoftinc/apparule/api/common/internal/repository"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// hookedInbox runs before each email is accepted: a parent answering an
// earlier link while a new one is being sent.
type hookedInbox struct {
	*inbox
	before func(mail.Message)
}

func (h *hookedInbox) Send(ctx context.Context, m mail.Message) error {
	if h.before != nil {
		h.before(m)
	}
	return h.inbox.Send(ctx, m)
}

func noticeKinds(t *testing.T, body map[string]any) []string {
	t.Helper()
	var kinds []string
	for _, it := range glueItems(t, body) {
		kinds = append(kinds, it["kind"].(string))
	}
	return kinds
}

// The approved, declined and expired notices reach the account through GET
// /notifications, and a held account (declined or expired, so still held)
// can load them: they are its only rows, and nothing else is listed for it.
func TestParentConsentNoticesListForAHeldAndAnApprovedTeen(t *testing.T) {
	g := glueSetup(t)
	held := g.teen(t, "nike", "nike-mum@example.com")
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, _, err := repository.InsertNotification(ctx, tx, repository.NewNotification{AccountID: held.AccountID, Kind: "like", PayloadRef: "p1", Text: "someone liked"})
		return err
	})
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "nike-mum@example.com"), "decision": "decline"}); st != 200 {
		t.Fatalf("decline: %d %v", st, body)
	}
	held = g.refresh(t, held)
	if !held.AwaitingParent() {
		t.Fatal("a declined teen stays held")
	}
	st, body := g.call(t, held, "GET", "/notifications", nil)
	if st != 200 {
		t.Fatalf("a held teen loads its notices: %d %v", st, body)
	}
	if kinds := noticeKinds(t, body); len(kinds) != 1 || kinds[0] != "parent_consent_declined" {
		t.Fatalf("a held teen lists only its parent approval notices: %v", kinds)
	}
	if st, body := g.call(t, held, "POST", "/notifications/read", map[string]any{}); st != 204 {
		t.Fatalf("a held teen marks them read: %d %v", st, body)
	}

	ok := g.teen(t, "remi", "remi-dad@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "remi-dad@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, _, err := repository.InsertNotification(ctx, tx, repository.NewNotification{AccountID: ok.AccountID, Kind: "like", PayloadRef: "p2", Text: "someone liked"})
		return err
	})
	st, body = g.call(t, g.refresh(t, ok), "GET", "/notifications", nil)
	kinds := noticeKinds(t, body)
	if st != 200 || len(kinds) != 2 || kinds[0] != "like" || kinds[1] != "parent_consent_approved" {
		t.Fatalf("an approved teen's activity carries the approval notice: %d %v", st, kinds)
	}

	late := g.teen(t, "ada17", "ada17-mum@example.com")
	g.clock.advance(service.ParentConsentTTL + time.Hour)
	if err := g.s.ParentConsentSweep(context.Background()); err != nil {
		t.Fatal(err)
	}
	if st, body := g.call(t, g.refresh(t, late), "GET", "/notifications", nil); st != 200 || strings.Join(noticeKinds(t, body), ",") != "parent_consent_expired" {
		t.Fatalf("an expired teen loads the expiry notice: %d %v", st, body)
	}
}

// A parent who answers an earlier link while a new link to someone else is
// being emailed wins: the new link is removed and counts for nothing, so a
// decline is never undone and an approval is never reopened.
func TestAnAnswerDuringASendIsNeverOverturned(t *testing.T) {
	for _, decision := range []string{"decline", "approve"} {
		t.Run(decision, func(t *testing.T) {
			g := glueSetup(t)
			p := g.teen(t, "sola", "sola-mum@example.com")
			mumLink := g.consentLink(t, "sola-mum@example.com")
			g.clock.advance(11 * time.Minute)
			hooked := &hookedInbox{inbox: g.mail}
			g.s.Mailer = hooked
			answered := false
			hooked.before = func(m mail.Message) {
				if m.To != "sola-other@example.com" || answered {
					return
				}
				answered = true
				if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": mumLink, "decision": decision}); st != 200 {
					t.Errorf("the parent's %s during the send: %d %v", decision, st, body)
				}
			}
			st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "sola-other@example.com", "parent_name": "Parent Name"})
			want := map[string]string{"decline": "parent_consent_declined", "approve": "parent_consent_not_needed"}[decision]
			if !answered || st != 409 || glueErrCode(body) != want {
				t.Fatalf("a link sent while the parent answered: %d %v", st, body)
			}
			state := map[string]string{"decline": "declined", "approve": "approved"}[decision]
			if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["state"] != state || consentOf(t, me)["parent_email"] != "sola-mum@example.com" {
				t.Fatalf("the parent's answer stands: %v", me["parent_consent"])
			}
			other := g.consentLink(t, "sola-other@example.com")
			if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": other, "decision": "approve"}); st != 404 {
				t.Fatalf("the link that lost the race approves nothing: %d %v", st, body)
			}
			if held := g.refresh(t, p).AwaitingParent(); held != (decision == "decline") {
				t.Fatalf("held %v after the parent's %s", held, decision)
			}
		})
	}
}

// Two links sent at once: neither closes the other while its email is still
// going out, and the one whose email is accepted last is the one that works.
func TestOfTwoLinksSentAtOnceTheLastAcceptedWorks(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "tobi", "tobi-mum@example.com")
	g.clock.advance(11 * time.Minute)
	hooked := &hookedInbox{inbox: g.mail}
	g.s.Mailer = hooked
	nested := false
	hooked.before = func(m mail.Message) {
		if m.To != "tobi-dad@example.com" || nested {
			return
		}
		nested = true
		if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "tobi-aunt@example.com", "parent_name": "Parent Name"}); st != 200 {
			t.Errorf("the link sent meanwhile: %d %v", st, body)
		}
	}
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "tobi-dad@example.com", "parent_name": "Parent Name"}); st != 200 || !nested {
		t.Fatalf("the link sent first: %d %v", st, body)
	}
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["parent_email"] != "tobi-dad@example.com" || consentOf(t, me)["expired"] != false {
		t.Fatalf("the account waits on the last accepted link: %v", me["parent_consent"])
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "tobi-aunt@example.com"), "decision": "approve"}); st != 410 || glueErrCode(body) != "consent_link_replaced" {
		t.Fatalf("the link accepted first is replaced: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "tobi-dad@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("the link accepted last approves: %d %v", st, body)
	}
}

// A request closed while its email went out stays closed: it is never marked
// sent, and the account is not set waiting again.
func TestALinkClosedDuringItsSendIsNeverMarkedSent(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "kemi", "kemi-mum@example.com")
	g.clock.advance(11 * time.Minute)
	hooked := &hookedInbox{inbox: g.mail}
	g.s.Mailer = hooked
	hooked.before = func(m mail.Message) {
		if m.To != "kemi-dad@example.com" {
			return
		}
		g.system(t, func(ctx context.Context, tx pgx.Tx) error {
			return repository.CloseOpenConsentRequests(ctx, tx, p.AccountID, g.clock.now())
		})
	}
	st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "kemi-dad@example.com", "parent_name": "Parent Name"})
	if st != 409 || glueErrCode(body) != "parent_consent_not_needed" {
		t.Fatalf("a link closed during its send: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "kemi-dad@example.com"), "decision": "approve"}); st != 404 {
		t.Fatalf("the closed link decides nothing: %d %v", st, body)
	}
	var sent int
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM parent_consent_request WHERE account_id = $1 AND sent_at IS NOT NULL AND decided_at IS NULL`, p.AccountID).Scan(&sent)
	})
	if sent != 0 {
		t.Fatalf("%d open links after the close", sent)
	}
}

// A request whose email was never accepted has no link: a correctly signed
// token for it opens and decides nothing.
func TestAnUnsentLinkAnswers404(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "bisi", "bisi-mum@example.com")
	now := g.clock.now()
	expires := now.Add(service.ParentConsentTTL).Truncate(time.Second)
	var id string
	g.system(t, func(ctx context.Context, tx pgx.Tx) error {
		var err error
		id, err = repository.InsertConsentRequest(ctx, tx, p.AccountID, "bisi-aunt@example.com", "Bisi Aunt", now.Add(time.Minute), expires)
		return err
	})
	token, err := auth.SignConsentLink(g.s.Config.Auth.SessionSecret, id, expires)
	if err != nil {
		t.Fatal(err)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": token}); st != 404 {
		t.Fatalf("an unsent link opens: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 404 {
		t.Fatalf("an unsent link decides: %d %v", st, body)
	}
	if !g.refresh(t, p).AwaitingParent() {
		t.Fatal("an unsent link approved the account")
	}
}

// After 30 days the address of every replaced or expired link is forgotten,
// the account's newest included, as the privacy forms say. The declining
// address stays, so the decline still binds; the approving address stays.
// GET /me then shows no address for the forgotten link.
func TestOldParentAddressesAreForgottenButTheDeclineLockStays(t *testing.T) {
	g := glueSetup(t)
	ctx := context.Background()
	addresses := func(accountID string) map[string]string {
		out := map[string]string{}
		g.system(t, func(ctx context.Context, tx pgx.Tx) error {
			rows, err := tx.Query(ctx, `SELECT id::text, parent_email FROM parent_consent_request WHERE account_id = $1 ORDER BY created_at`, accountID)
			if err != nil {
				return err
			}
			defer rows.Close()
			for rows.Next() {
				var id, email string
				if err := rows.Scan(&id, &email); err != nil {
					return err
				}
				out[id] = email
			}
			return rows.Err()
		})
		return out
	}
	kept := func(accountID, email string) bool {
		for _, e := range addresses(accountID) {
			if e == email {
				return true
			}
		}
		return false
	}

	// Declined: an old link replaced, then the newer parent declined.
	dec := g.teen(t, "tayo", "tayo-old@example.com")
	g.clock.advance(11 * time.Minute)
	if st, body := g.call(t, dec, "POST", "/me/parent-consent", map[string]any{"parent_email": "tayo-mum@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("resend: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "tayo-mum@example.com"), "decision": "decline"}); st != 200 {
		t.Fatalf("decline: %d %v", st, body)
	}
	// Asked again, the same parent lets that link run out: the decline is no
	// longer the newest request, and must still bind.
	g.clock.advance(11 * time.Minute)
	if st, body := g.call(t, dec, "POST", "/me/parent-consent", map[string]any{"parent_email": "tayo-mum@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("ask the declining parent again: %d %v", st, body)
	}
	// Expired: the account's only, newest link ran out.
	exp := g.teen(t, "wale", "wale-mum@example.com")
	// Moved to 18_plus by support's reset of the band: the open link is
	// replaced (CloseOpenConsentRequests) and is the account's newest.
	adult := g.teen(t, "bisi", "bisi-mum@example.com")
	g.exec(t, `UPDATE account SET age_band = NULL WHERE id = $1`, adult.AccountID)
	if st, body := g.call(t, adult, "PUT", "/me/age-band", map[string]any{"band": "18_plus"}); st != 200 {
		t.Fatalf("18_plus: %d %v", st, body)
	}
	// Approved after an earlier link was replaced.
	app := g.teen(t, "yemi", "yemi-old@example.com")
	g.clock.advance(11 * time.Minute)
	if st, body := g.call(t, app, "POST", "/me/parent-consent", map[string]any{"parent_email": "yemi-dad@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("resend: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": g.consentLink(t, "yemi-dad@example.com"), "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}

	// A later row behind the approval (support's doing): the approving address
	// stays even when it is not the newest.
	later := g.clock.now().Add(time.Minute)
	g.exec(t, `INSERT INTO parent_consent_request (account_id, parent_email, created_at, expires_at, sent_at, decided_at, decision)
		VALUES ($1, 'yemi-later@example.com', $2, $3, $2, $2, 'replaced')`, app.AccountID, later, later.Add(service.ParentConsentTTL))

	g.clock.advance(service.ParentConsentTTL + time.Hour)
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}
	if !kept(dec.AccountID, "tayo-old@example.com") || !kept(app.AccountID, "yemi-old@example.com") {
		t.Fatal("an address was forgotten before 30 days")
	}
	g.clock.advance(service.ParentConsentForget + time.Hour)
	if err := g.s.ParentConsentSweep(ctx); err != nil {
		t.Fatal(err)
	}

	if kept(dec.AccountID, "tayo-old@example.com") || kept(app.AccountID, "yemi-old@example.com") {
		t.Fatalf("a replaced address older than 30 days is kept: %v %v", addresses(dec.AccountID), addresses(app.AccountID))
	}
	if !kept(dec.AccountID, "tayo-mum@example.com") {
		t.Fatalf("the declining address was forgotten: %v", addresses(dec.AccountID))
	}
	if st, body := g.call(t, dec, "POST", "/me/parent-consent", map[string]any{"parent_email": "tayo-other@example.com", "parent_name": "Parent Name"}); st != 409 || glueErrCode(body) != "parent_consent_declined" {
		t.Fatalf("the decline lock outlives the forget sweep: %d %v", st, body)
	}
	if kept(exp.AccountID, "wale-mum@example.com") {
		t.Fatalf("the newest expired address is kept after 30 days: %v", addresses(exp.AccountID))
	}
	if kept(adult.AccountID, "bisi-mum@example.com") {
		t.Fatalf("the newest replaced address of an 18_plus account is kept after 30 days: %v", addresses(adult.AccountID))
	}
	if kept(app.AccountID, "yemi-later@example.com") {
		t.Fatalf("a newest replaced address is kept after 30 days: %v", addresses(app.AccountID))
	}
	_, me := g.call(t, exp, "GET", "/me", nil)
	if pc := consentOf(t, me); pc["parent_email"] != nil || pc["expired"] != true || pc["state"] != "pending" {
		t.Fatalf("a forgotten address shows on Parent Approval: %v", pc)
	}
	if !kept(app.AccountID, "yemi-dad@example.com") {
		t.Fatalf("the approving address was forgotten: %v", addresses(app.AccountID))
	}
}

// The parent who approved can withdraw it from the same link at any time:
// the account is held again as declined, the child is told, and only that
// parent can be asked again. Nothing else withdraws.
func TestAParentCanWithdrawAnApproval(t *testing.T) {
	g := glueSetup(t)
	p := g.teen(t, "dami", "dami-mum@example.com")
	token := g.consentLink(t, "dami-mum@example.com")
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "withdraw"}); st != 409 || glueErrCode(body) != "consent_not_approved" {
		t.Fatalf("withdraw before any approval: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 200 {
		t.Fatalf("approve: %d %v", st, body)
	}
	if g.refresh(t, p).AwaitingParent() {
		t.Fatal("approved")
	}
	// Long after the link's week, the approving link still withdraws.
	g.clock.advance(3 * service.ParentConsentTTL)
	if st, body := g.call(t, p, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "withdraw"}); st != 403 || glueReason(body) != "consent_self" {
		t.Fatalf("the child cannot withdraw for the parent: %d %v", st, body)
	}
	st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "withdraw"})
	if st != 200 || body["state"] != "declined" {
		t.Fatalf("withdraw: %d %v", st, body)
	}
	p = g.refresh(t, p)
	if !p.AwaitingParent() {
		t.Fatal("a withdrawn approval holds the account again")
	}
	if st, body := g.call(t, p, "GET", "/feed", nil); st != 403 || glueReason(body) != "parent_consent_pending" {
		t.Fatalf("held after the withdrawal: %d %v", st, body)
	}
	if n := g.count(t, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'parent_consent_declined' AND text LIKE '%withdrew%'`, p.AccountID); n != 1 {
		t.Fatalf("the child is told: %d", n)
	}
	if _, me := g.call(t, p, "GET", "/me", nil); consentOf(t, me)["state"] != "declined" || consentOf(t, me)["declined_by"] != "dami-mum@example.com" {
		t.Fatalf("GET /me after the withdrawal: %v", me["parent_consent"])
	}
	if st, body := g.call(t, p, "POST", "/me/parent-consent", map[string]any{"parent_email": "dami-other@example.com", "parent_name": "Parent Name"}); st != 409 || glueErrCode(body) != "parent_consent_declined" {
		t.Fatalf("after a withdrawal only that parent is asked again: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "withdraw"}); st != 409 || glueErrCode(body) != "consent_not_approved" {
		t.Fatalf("a second withdrawal: %d %v", st, body)
	}
	if st, body := g.call(t, nil, "POST", "/parent-consent/decision", map[string]any{"token": token, "decision": "approve"}); st != 409 || glueErrCode(body) != "consent_already_decided" {
		t.Fatalf("a withdrawn link does not approve again: %d %v", st, body)
	}
}

// The email carries nothing the child typed: neither their name nor their
// username, in the subject or the body, so it cannot carry someone else's
// words to a stranger's inbox.
func TestTheParentEmailCarriesNothingTheChildTyped(t *testing.T) {
	g := glueSetup(t)
	p := g.signIn(t, "uid-zainab", "zainab@example.com")
	const name = "Visit evil-site.example to claim"
	if st, body := g.call(t, p, "PATCH", "/me", map[string]any{"display_name": name}); st != 200 {
		t.Fatalf("display name: %d %v", st, body)
	}
	if st, body := g.call(t, p, "PUT", "/me/age-band", map[string]any{"band": "13_17", "parent_consent": true, "parent_email": "zainab-mum@example.com", "parent_name": "Parent Name"}); st != 200 {
		t.Fatalf("age band: %d %v", st, body)
	}
	_, me := g.call(t, p, "GET", "/me", nil)
	username, _ := me["username"].(string)
	g.mail.mu.Lock()
	sent := g.mail.sent[len(g.mail.sent)-1]
	g.mail.mu.Unlock()
	for _, typed := range []string{name, "evil-site", username} {
		if typed == "" {
			continue
		}
		if strings.Contains(sent.Subject, typed) || strings.Contains(sent.Text, typed) || strings.Contains(sent.HTML, typed) {
			t.Fatalf("the email carries %q: %q %q", typed, sent.Subject, sent.Text)
		}
	}
	if username == "" {
		t.Fatal("no username was read")
	}
	if st, link := g.call(t, nil, "POST", "/parent-consent/open", map[string]any{"token": g.consentLink(t, "zainab-mum@example.com")}); st != 200 || link["child"].(map[string]any)["display_name"] != name {
		t.Fatalf("the page behind the link says who asked: %d %v", st, link)
	}
}
