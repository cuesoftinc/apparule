package service_test

import (
	"context"
	"net/http"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// A staff member who is a party to a case never decides it (403 own_case): the shopper or designer of a disputed
// order, of a money outcome's order, the owner or reporter of a reported subject, the person behind an upload appeal,
// the account being verified, the advertiser, the paused designer and the host of a live stream. Any other staff
// member decides as before.

func makeStaffIn(t *testing.T, e *env, p *service.Principal) *service.Principal {
	t.Helper()
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET is_staff = true WHERE id = $1`, p.AccountID)
		return err
	})
	return e.refresh(t, p)
}

func TestStaffWhoArePartyToADisputeCannotResolveIt(t *testing.T) {
	e := srSetup(t)
	ctx := context.Background()
	customer, designer, outsider := e.user(t, "oc-cust"), e.designer(t, "oc-des"), e.user(t, "oc-staff")
	id := insertPaymentOrder(t, e.env, customer, designer, "apr_owncase", "held", "shipped")
	if _, err := e.s.Dispute(ctx, customer, id, "size_wrong", nil); err != nil {
		t.Fatal(err)
	}
	customer, designer, outsider = makeStaffIn(t, e.env, customer), makeStaffIn(t, e.env, designer), makeStaffIn(t, e.env, outsider)

	path := "/api/v1/moderation/requests/" + id
	for who, p := range map[string]*service.Principal{"customer": customer, "designer": designer} {
		if r := e.call(t, p, "POST", path+"/resolve", map[string]any{"outcome": "refunded"}); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
			t.Fatalf("staff who are the order's %s resolve it: %d %s", who, r.Status, r.Raw)
		}
		if got := e.text(t, `SELECT status FROM request WHERE id = $1`, id); got != "disputed" {
			t.Fatalf("a refused resolution by the %s moved the order to %s", who, got)
		}
		// Support's thread message is staff speaking for the case: a party can't post as support either.
		if r := e.call(t, p, "POST", path+"/messages", map[string]any{"body": "Support here"}); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
			t.Fatalf("staff who are the order's %s write as support: %d %s", who, r.Status, r.Raw)
		}
	}
	if n := countWhere(t, e.env, `SELECT count(*) FROM thread_message WHERE request_id = $1 AND author_is_staff`, id); n != 0 {
		t.Fatalf("a refused support message was kept: %d", n)
	}
	if r := e.call(t, outsider, "POST", path+"/messages", map[string]any{"body": "Support here"}); r.Status >= 300 {
		t.Fatalf("staff who are no party write into the thread: %d %s", r.Status, r.Raw)
	}
	if r := e.call(t, outsider, "POST", path+"/resolve", map[string]any{"outcome": "refunded"}); r.Status != http.StatusOK {
		t.Fatalf("staff who are no party resolve the dispute: %d %s", r.Status, r.Raw)
	}
	if got := e.text(t, `SELECT status FROM request WHERE id = $1`, id); got == "disputed" {
		t.Fatalf("the resolution left the order disputed")
	}
}

func TestStaffWhoArePartyToAMoneyOutcomeCannotResolveOrResendIt(t *testing.T) {
	e := srSetup(t)
	customer, designer, outsider := e.user(t, "ocm-cust"), e.designer(t, "ocm-des"), e.user(t, "ocm-staff")
	orderID := insertPaymentOrder(t, e.env, customer, designer, "apr_ocmoney", "held", "delivered")
	failed := uuid.NewString()
	e.deliver(t, kafka.EventPaymentsOutcome, map[string]any{"outcome_id": failed, "kind": "payout_failed", "request_id": orderID, "reason": "provider_refused"}, e.s.OnPaymentOutcome)
	customer, designer, outsider = makeStaffIn(t, e.env, customer), makeStaffIn(t, e.env, designer), makeStaffIn(t, e.env, outsider)

	for who, p := range map[string]*service.Principal{"customer": customer, "designer": designer} {
		if r := e.call(t, p, "POST", "/api/v1/moderation/money/"+failed+"/resolve", map[string]any{"note": "paid by hand"}); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
			t.Fatalf("staff who are the order's %s close its money outcome: %d %s", who, r.Status, r.Raw)
		}
		if r := e.call(t, p, "POST", "/api/v1/moderation/money/"+failed+"/resend-payout", nil); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
			t.Fatalf("staff who are the order's %s resend its payout: %d %s", who, r.Status, r.Raw)
		}
	}
	if n := countWhere(t, e.env, `SELECT count(*) FROM payment_outcome WHERE outcome_id = $1 AND resolved_at IS NOT NULL`, failed); n != 0 {
		t.Fatal("a refused close was kept")
	}
	if r := e.call(t, outsider, "POST", "/api/v1/moderation/money/"+failed+"/resolve", map[string]any{"note": "paid by hand"}); r.Status != http.StatusOK {
		t.Fatalf("staff who are no party close it: %d %s", r.Status, r.Raw)
	}
}

func TestStaffWhoOwnOrReportedASubjectCannotDecideTheReport(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	owner := e.signIn(t, "uid-ocr-owner", "ocr-owner@example.com")
	reporter := e.signIn(t, "uid-ocr-reporter", "ocr-reporter@example.com")
	outsider := e.signIn(t, "uid-ocr-staff", "ocr-staff@example.com")
	rep, err := e.s.FileReport(ctx, reporter, "account", owner.Username, "spam", nil)
	if err != nil {
		t.Fatal(err)
	}
	owner, reporter, outsider = makeStaffIn(t, e, owner), makeStaffIn(t, e, reporter), makeStaffIn(t, e, outsider)
	for who, p := range map[string]*service.Principal{"reported account": owner, "reporter": reporter} {
		if _, err := e.s.ActOnReport(ctx, p, rep.ID, "dismiss"); code(err) != "own_case" {
			t.Fatalf("staff who are the %s decide the report: %v", who, err)
		}
	}
	if n := countWhere(t, e, `SELECT count(*) FROM report WHERE id = $1 AND status = 'open'`, rep.ID); n != 1 {
		t.Fatal("a refused decision closed the report")
	}
	if out, err := e.s.ActOnReport(ctx, outsider, rep.ID, "dismiss"); err != nil || out.Status != "dismissed" {
		t.Fatalf("staff who are no party decide it: %v %+v", err, out)
	}
}

func TestStaffCannotDecideTheAppealOfTheirOwnUpload(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	h := holdUpload(t, e, time.Now().Add(time.Hour))
	if _, err := e.s.AskForReview(ctx, h.designer, h.token); err != nil {
		t.Fatal(err)
	}
	reportID := scalar[string](t, e, `SELECT appeal_report_id::text FROM upload_moderation WHERE decision_id = $1`, h.decision)
	self := makeStaffIn(t, e, h.designer)
	if _, err := e.s.ActOnReport(ctx, self, reportID, "dismiss"); code(err) != "own_case" {
		t.Fatalf("staff decide the appeal of their own upload: %v", err)
	}
	if rep, err := e.s.ActOnReport(ctx, staffOf(t, e), reportID, "dismiss"); err != nil || rep.Status != "dismissed" {
		t.Fatalf("another staff member decides it: %v %+v", err, rep)
	}
}

func TestStaffCannotDecideTheirOwnVerification(t *testing.T) {
	e := socialSetup(t)
	ada := e.pressUser(t, "ocv-ada")
	if r := e.call(t, ada, "POST", "/me/press-profile/verification", map[string]any{"evidence_url": "https://example.com/proof"}); r.Status != 200 {
		t.Fatalf("request: %d %s", r.Status, r.Body)
	}
	e.makeStaff(t, ada)
	ada = e.refresh(t, ada)
	if r := e.call(t, ada, "POST", "/staff/verifications/press/"+ada.Username, map[string]any{"decision": "approve"}); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
		t.Fatalf("staff approve their own press verification: %d %s", r.Status, r.Body)
	}
	if got := e.text(t, `SELECT status FROM press_profile WHERE account_id = $1`, ada.AccountID); got != "pending" {
		t.Fatalf("a refused decision changed the request: %s", got)
	}
	staff := e.staffUser(t, "ocv-staff")
	if r := e.call(t, staff, "POST", "/staff/verifications/press/"+ada.Username, map[string]any{"decision": "approve"}); r.Status != 200 {
		t.Fatalf("another staff member approves: %d %s", r.Status, r.Body)
	}
}

func TestStaffCannotDecideTheirOwnAd(t *testing.T) {
	a := adsSetup(t)
	d := a.designer(t)
	post := a.post(t, d, "Tailored agbada")
	unsure := a.create(t, d, campaignBody(post, map[string]any{"name": "Maybe", "creative": map[string]any{"kind": "story_ad", "media_id": a.adMedia(t, d, "ad_creative", 0), "headline": "Maybe the best", "cta": "view_look"}, "placements": []string{"story"}, "budget_minor": 2000000}))
	if r := a.must(t, a.call(t, d, "POST", "/ads/campaigns/"+unsure+"/submit", nil), 200); r.str("status") != "in_review" {
		t.Fatalf("unsure: %s", r.Raw)
	}
	creative := a.creativeOf(t, unsure)
	d = makeStaffIn(t, a.env, d)
	if r := a.call(t, d, "POST", "/moderation/ads/"+creative+"/decision", map[string]any{"outcome": "approve"}); r.Status != http.StatusForbidden || r.errCode() != "own_case" {
		t.Fatalf("staff approve their own ad: %d %s", r.Status, r.Raw)
	}
	if n := a.count(t, `SELECT count(*) FROM ad_campaign WHERE id = $1 AND status = 'in_review'`, unsure); n != 1 {
		t.Fatal("a refused decision moved the campaign")
	}
	staff := makeStaffIn(t, a.env, a.person(t, "18_plus", false))
	if r := a.call(t, staff, "POST", "/moderation/ads/"+creative+"/decision", map[string]any{"outcome": "approve"}); r.Status != 200 {
		t.Fatalf("another staff member decides it: %d %s", r.Status, r.Raw)
	}
}

func TestStaffCannotClearTheirOwnDesignerPause(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	designer := e.signIn(t, "uid-ocp-designer", "ocp-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Paused", ""); err != nil {
		t.Fatal(err)
	}
	designer = makeStaffIn(t, e, e.refresh(t, designer))
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `INSERT INTO designer_pause (designer_id) VALUES ($1)`, *designer.DesignerID)
		return err
	})
	if err := e.s.ClearDesignerPause(ctx, designer, designer.Username); code(err) != "own_case" {
		t.Fatalf("staff clear their own pause: %v", err)
	}
	if n := countWhere(t, e, `SELECT count(*) FROM designer_pause WHERE designer_id = $1 AND cleared_at IS NULL`, *designer.DesignerID); n != 1 {
		t.Fatal("a refused clear lifted the pause")
	}
	if err := e.s.ClearDesignerPause(ctx, staffOf(t, e), designer.Username); err != nil {
		t.Fatalf("another staff member clears it: %v", err)
	}
}

func TestStaffCannotCutTheirOwnLiveStream(t *testing.T) {
	e := socialSetup(t)
	host := e.designer(t, "ochost", true)
	id := e.goLive(t, host, "Mine")
	e.makeStaff(t, host)
	host = e.refresh(t, host)
	if r := e.call(t, host, "POST", "/moderation/live/"+id+"/cut", map[string]any{"reason": "staff"}); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
		t.Fatalf("staff cut their own stream: %d %s", r.Status, r.Body)
	}
	if got := e.text(t, `SELECT status FROM live_stream WHERE id = $1`, id); got != "live" {
		t.Fatalf("a refused cut ended the stream: %s", got)
	}
	staff := e.staffUser(t, "ocstaff")
	if r := e.call(t, staff, "POST", "/moderation/live/"+id+"/cut", map[string]any{"reason": "staff"}); r.Status != http.StatusNoContent {
		t.Fatalf("another staff member cuts it: %d %s", r.Status, r.Body)
	}
}

// A member of a reported conversation is a party to it: a staff member in the conversation can't decide its report,
// even one they did not file and that names no account.
func TestStaffInAReportedConversationCannotDecideItsReport(t *testing.T) {
	g := glueSetup(t)
	bob, rita, sam := g.person(t, "ocbob"), g.person(t, "ocrita"), g.person(t, "ocsam")
	group, msgs := g.conversation(t, "group", []*service.Principal{bob, rita, sam}, 3)
	st, b := g.call(t, sam, "POST", "/reports", map[string]any{"subject_kind": "conversation", "subject_id": group, "reason": "harassment"})
	if st != 201 {
		t.Fatalf("report: %d %v", st, b)
	}
	report := b["id"].(string)
	g.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, rita.AccountID)
	rita = g.refresh(t, rita)
	for name, body := range map[string]map[string]any{
		"dismiss":        {"action": "dismiss"},
		"remove_message": {"action": "remove_message", "message_ids": []string{msgs[2]}},
		"suspend bob":    {"action": "suspend_account", "account": bob.Username},
	} {
		if st, b := g.act(t, rita, report, body); st != http.StatusForbidden || b["error"].(map[string]any)["code"] != "own_case" {
			t.Fatalf("%s by a member of the conversation: %d %v", name, st, b)
		}
	}
	if n := g.count(t, `SELECT count(*) FROM report WHERE id = $1 AND status = 'open'`, report); n != 1 {
		t.Fatal("a refused decision closed the report")
	}
	if st, b := g.act(t, g.staff(t), report, map[string]any{"action": "dismiss"}); st != 200 {
		t.Fatalf("staff outside the conversation decide it: %d %v", st, b)
	}
}

// The designer behind a suspended client agreement can't uphold or void it as staff.
func TestStaffCannotSettleAConsentOfTheirOwnClient(t *testing.T) {
	for _, outcome := range []string{"uphold", "void"} {
		t.Run(outcome, func(t *testing.T) {
			e := srSetup(t)
			ada := e.cbDesigner(t, "ada")
			id := e.consentClient(t, ada, "real@client.example.com")
			c := e.conflictSetup(t, ada, id)
			e.answer(t, c.oldLink, "withdraw")
			e.exec(t, `UPDATE account SET is_staff = true WHERE id = $1`, ada.AccountID)
			path := "/api/v1/moderation/consents/" + c.standing + "/" + outcome
			if r := e.call(t, ada, "POST", path, nil); r.Status != http.StatusForbidden || r.errCode(t) != "own_case" {
				t.Fatalf("the designer as staff %s their own client's agreement: %d %s", outcome, r.Status, r.Raw)
			}
			if r := e.call(t, e.staff(t), "POST", path, nil); r.Status != http.StatusOK {
				t.Fatalf("another staff member %s it: %d %s", outcome, r.Status, r.Raw)
			}
		})
	}
}
