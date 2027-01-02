package service_test

import (
	"context"
	"encoding/json"
	"strings"
	"testing"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/i18n"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// Everyone gets the notice once, in their language; our test accounts get none; a client that doesn't know it gets one it can open; each
// designer is mailed once, and a shopper never.
func TestTheTermsNoticeReachesEveryoneOnce(t *testing.T) {
	e := setup(t)
	ctx := context.Background()
	const skip = `^qa\+`
	designer := e.signIn(t, "uid-terms-designer", "terms-designer@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, designer, "Terms", ""); err != nil {
		t.Fatal(err)
	}
	shopper := e.signIn(t, "uid-terms-shopper", "terms-shopper@example.com")
	tester := e.signIn(t, "uid-terms-tester", "qa+terms@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, tester, "Tester", ""); err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET language = 'sw' WHERE id = $1`, shopper.AccountID)
		return err
	})
	noEmail := e.signIn(t, "uid-terms-no-email", "terms-no-email@example.com")
	placeholder := e.signIn(t, "uid-terms-placeholder", "terms-placeholder@example.com")
	if _, err := enableAdultDesigner(e.s, ctx, placeholder, "Placeholder", ""); err != nil {
		t.Fatal(err)
	}
	e.system(t, func(ctx context.Context, tx pgx.Tx) error { // as 0009 left some accounts
		if _, err := tx.Exec(ctx, `UPDATE account SET email = NULL WHERE id = $1`, noEmail.AccountID); err != nil {
			return err
		}
		_, err := tx.Exec(ctx, `UPDATE account SET email = 'deleted+' || id || '@invalid' WHERE id = $1`, placeholder.AccountID)
		return err
	})
	if _, err := e.s.SendTermsNotice(ctx, ""); err == nil {
		t.Fatal("a run that names no test accounts must be refused")
	}
	e.outbox(t, kafka.EventNotificationsCreated)
	for range 2 {
		if _, err := e.s.SendTermsNotice(ctx, skip); err != nil {
			t.Fatal(err)
		}
	}
	if sent := e.outbox(t, kafka.EventNotificationsCreated); len(sent) != 0 {
		t.Fatalf("the row sends no push and no mail: %+v", sent)
	}
	type row struct {
		Kind, Text string
		Params     map[string]string
	}
	rows := func(p *service.Principal, handles string) []row {
		out, err := e.s.Notifications(ctx, p, service.Paging{Limit: 50}, "", handles)
		if err != nil {
			t.Fatal(err)
		}
		raw, _ := json.Marshal(out)
		var page struct{ Items []row }
		if err := json.Unmarshal(raw, &page); err != nil {
			t.Fatal(err)
		}
		var found []row
		for _, r := range page.Items {
			if r.Text == i18n.T("en", "n.terms_update") || r.Text == i18n.T("sw", "n.terms_update") {
				found = append(found, r)
			}
		}
		return found
	}
	if got := rows(shopper, "terms_update"); len(got) != 1 || got[0].Kind != "terms_update" || got[0].Text != i18n.T("sw", "n.terms_update") ||
		got[0].Params["body"] != i18n.T("sw", "n.terms_update_body") || got[0].Params["url"] == "" {
		t.Fatalf("one row, in Swahili, with the full text: %+v", got)
	}
	if got := rows(designer, ""); len(got) != 1 || got[0].Kind != "report_update" || got[0].Text != i18n.T("en", "n.terms_update") {
		t.Fatalf("an installed app gets a kind it lists: %+v", got)
	}
	if got := rows(tester, "terms_update"); len(got) != 0 {
		t.Fatalf("a test account gets nothing: %+v", got)
	}
	if got := rows(noEmail, "terms_update"); len(got) != 1 {
		t.Fatalf("an account without an email address gets the row too: %+v", got)
	}
	unreachable := 0
	for range 2 {
		_, n, err := e.s.MailTermsNotice(ctx, skip, 100)
		if err != nil {
			t.Fatal(err)
		}
		unreachable += n
	}
	if unreachable != 1 {
		t.Fatalf("the placeholder address is counted once: %d", unreachable)
	}
	mailed := map[string]int{}
	for _, m := range e.outbox(t, kafka.EventNotificationsCreated) {
		to := m["recipient"].(map[string]any)
		mailed[to["email"].(string)]++
		if m["kind"] != "terms_update" || len(to["push_tokens"].([]any)) != 0 || strings.Contains(to["email"].(string), "qa+") || strings.HasSuffix(to["email"].(string), "@invalid") {
			t.Fatalf("a mail only, never to a test account or a placeholder: %+v", m)
		}
	}
	if mailed["terms-designer@example.com"] != 1 || mailed["terms-shopper@example.com"] != 0 {
		t.Fatalf("each designer once, no shopper: %v", mailed)
	}
}
