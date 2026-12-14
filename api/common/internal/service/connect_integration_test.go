package service_test

import (
	"context"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"reflect"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/jackc/pgx/v5"

	"github.com/cuesoftinc/apparule/api/common/internal/config"
	"github.com/cuesoftinc/apparule/api/common/internal/kafka"
	"github.com/cuesoftinc/apparule/api/common/internal/model"
	"github.com/cuesoftinc/apparule/api/common/internal/service"
)

// fakeConnect is Stripe Connect as a test double: it records what it was asked.
type fakeConnect struct {
	mu       sync.Mutex
	created  []string
	links    []string
	account  service.ConnectAccount
	failLink bool
	// Closing: funds is what HasBalance says; deleteErr and rejectErr fail those calls; calls records them.
	funds                bool
	deleteErr, rejectErr error
	calls                []string
	dashboard            error
}

func (f *fakeConnect) LoginLink(_ context.Context, id string) (*model.DashboardLink, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.dashboard != nil {
		return nil, f.dashboard
	}
	return &model.DashboardLink{URL: "https://connect.stripe.test/express/" + id}, nil
}

func (f *fakeConnect) HasBalance(_ context.Context, id string) (bool, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, "balance "+id)
	return f.funds, nil
}

func (f *fakeConnect) Delete(_ context.Context, id string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, "delete "+id)
	return f.deleteErr
}

func (f *fakeConnect) Reject(_ context.Context, id string) error {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.calls = append(f.calls, "reject "+id)
	return f.rejectErr
}

func (f *fakeConnect) CreateAccount(_ context.Context, designerID, country, _ string) (*service.ConnectAccount, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	f.created = append(f.created, designerID+":"+country)
	f.account.ID = "acct_test_1"
	a := f.account
	return &a, nil
}

func (f *fakeConnect) Account(_ context.Context, id string) (*service.ConnectAccount, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	a := f.account
	a.ID = id
	return &a, nil
}

func (f *fakeConnect) AccountLink(_ context.Context, id, back, again string) (*model.ConnectLink, error) {
	f.mu.Lock()
	defer f.mu.Unlock()
	if f.failLink {
		return nil, fmt.Errorf("down")
	}
	f.links = append(f.links, id+"|"+back+"|"+again)
	return &model.ConnectLink{URL: "https://connect.stripe.test/setup/" + id, ExpiresAt: time.Now().Add(5 * time.Minute)}, nil
}

func designerIn(t *testing.T, e *env, uid, country string) *service.Principal {
	t.Helper()
	p := e.signIn(t, uid, uid+"@example.com")
	if _, err := enableAdultDesigner(e.s, context.Background(), p, "Connect "+uid, ""); err != nil {
		t.Fatal(err)
	}
	p = e.refresh(t, p)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET age_band = '18_plus', profile_location = jsonb_build_object('city', 'X', 'state', '', 'country', $2::text) WHERE id = $1`, p.AccountID, country)
		return err
	})
	return p
}

func TestConnectOnboardingByCountryAndStatusFromWebhooks(t *testing.T) {
	e, _ := stripeOrders(t)
	fake := &fakeConnect{}
	e.s.Connect = fake
	ctx := context.Background()

	us := designerIn(t, e, "connect-us", "US")
	acct, err := e.s.PayoutAccount(ctx, us)
	if err != nil || acct.Route != "stripe" || acct.Country == nil || *acct.Country != "US" || acct.Connect == nil || acct.Connect.State != "none" {
		t.Fatalf("before onboarding: %+v %v", acct, err)
	}
	link, err := e.s.StartConnectOnboarding(ctx, us, "", "")
	if err != nil || !strings.HasPrefix(link.URL, "https://connect.stripe.test/setup/acct_test_1") {
		t.Fatalf("link: %+v %v", link, err)
	}
	if got := fake.links[0]; got != "acct_test_1|https://apparule.test/dashboard/settings/payout?connect=return|https://apparule.test/dashboard/settings/payout?connect=refresh" {
		t.Fatalf("return and refresh urls: %s", got)
	}
	// A second call reuses the account and only makes a new link.
	if _, err := e.s.StartConnectOnboarding(ctx, us, "https://apparule.test/dashboard/settings/payout?connect=back", ""); err != nil || len(fake.created) != 1 || len(fake.links) != 2 {
		t.Fatalf("second link: created %d links %d %v", len(fake.created), len(fake.links), err)
	}
	if _, err := e.s.StartConnectOnboarding(ctx, us, "https://evil.example/x", ""); code(err) != "validation_failed" {
		t.Fatalf("a return address off the web app: %v", err)
	}

	// Reading the status asks Stripe while not active.
	fake.account = service.ConnectAccount{DetailsSubmitted: true, CurrentlyDue: []string{"individual.verification.document"}}
	acct, _ = e.s.PayoutAccount(ctx, us)
	if acct.Connect.State != "needs_info" || len(acct.Connect.Due) != 1 || acct.KYCState != "pending" {
		t.Fatalf("needs info: %+v %+v", acct, acct.Connect)
	}

	// A signed account.updated activates it; kyc_state follows, so orders open.
	event := `{"id":"evt_acct_1","type":"account.updated","account":"acct_test_1","data":{"object":{"id":"acct_test_1","details_submitted":true,"payouts_enabled":true,"capabilities":{"transfers":"active"},"requirements":{"currently_due":[],"past_due":[]}}}}`
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), "whsec_wrong", time.Now())); err == nil {
		t.Fatal("a wrong signature must be refused")
	}
	if acct, _ = e.s.PayoutAccount(ctx, us); acct.Connect.State == "active" {
		t.Fatal("a refused event changed the account")
	}
	fake.account = service.ConnectAccount{DetailsSubmitted: true}
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	acct, _ = e.s.PayoutAccount(ctx, us)
	if acct.Connect.State != "active" || acct.KYCState != "verified" || len(acct.Connect.Due) != 0 {
		t.Fatalf("after account.updated: %+v %+v", acct, acct.Connect)
	}

	// A Nigerian designer is Paystack's: no Connect, banks as before.
	ng := designerIn(t, e, "connect-ng", "NG")
	if acct, _ = e.s.PayoutAccount(ctx, ng); acct.Route != "paystack" || acct.Connect != nil {
		t.Fatalf("Nigeria: %+v", acct)
	}
	if _, err := e.s.StartConnectOnboarding(ctx, ng, "", ""); code(err) != "payout_route_not_stripe" {
		t.Fatalf("Connect for a Paystack country: %v", err)
	}
	if _, err := e.s.SubmitPayoutAccount(ctx, us, "044", "0123456789"); code(err) != "payout_route_stripe" {
		t.Fatalf("a bank account for a Stripe country: %v", err)
	}
	// A country with no provider.
	zz := designerIn(t, e, "connect-zz", "KP")
	if acct, _ = e.s.PayoutAccount(ctx, zz); acct.Route != "none" {
		t.Fatalf("no route: %+v", acct)
	}
	if _, err := e.s.StartConnectOnboarding(ctx, zz, "", ""); code(err) != "payout_route_not_stripe" {
		t.Fatalf("Connect with no route: %v", err)
	}
}

func TestStripeTransferEventsReachCommerceOnce(t *testing.T) {
	e, _ := stripeOrders(t)
	ctx := context.Background()
	ref := "po_" + strings.Repeat("ab", 16)
	event := fmt.Sprintf(`{"id":"evt_tr_1","type":"transfer.reversed","data":{"object":{"id":"tr_1","amount":4050,"currency":"usd","reversed":true,"metadata":{"reference":%q}}}}`, ref)
	sig := stripeSignature([]byte(event), stripeWebhookSecret, time.Now())
	for i := 0; i < 2; i++ {
		if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), sig); err != nil {
			t.Fatal(err)
		}
	}
	got := e.outbox(t, kafka.EventPaymentsProviderEvent)
	if len(got) != 1 || got[0]["provider"] != "stripe" || got[0]["event"] != "transfer.reversed" {
		t.Fatalf("%d events: %v", len(got), got)
	}
	p, _ := got[0]["payload"].(map[string]any)
	if p["reference"] != ref || p["transfer_code"] != "tr_1" || p["currency"] != "USD" || p["status"] != "reversed" {
		t.Fatalf("payload %v", p)
	}
	// A transfer that is not one of our payouts is acknowledged and dropped.
	other := `{"id":"evt_tr_2","type":"transfer.created","data":{"object":{"id":"tr_2","amount":1,"currency":"usd","metadata":{}}}}`
	if err := e.s.ReceiveStripeWebhook(ctx, []byte(other), stripeSignature([]byte(other), stripeWebhookSecret, time.Now())); err != nil {
		t.Fatal(err)
	}
	if n := len(e.outbox(t, kafka.EventPaymentsProviderEvent)); n != 0 {
		t.Fatalf("a foreign transfer reached commerce: %d", n)
	}
}

type roundTrip func(*http.Request) (*http.Response, error)

func (f roundTrip) RoundTrip(r *http.Request) (*http.Response, error) { return f(r) }

// The real client posts what Stripe documents: an Express account asking for
// transfers, with an idempotency key, then an onboarding account link.
func TestConnectClientSendsStripesRequests(t *testing.T) {
	e, _ := stripeOrders(t)
	var seen []string
	e.s.StripeHTTPClient = &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
		b, _ := io.ReadAll(r.Body)
		form, _ := url.ParseQuery(string(b))
		reply := `{"id":"acct_real_1","details_submitted":false,"payouts_enabled":false,"capabilities":{"transfers":"inactive"},"requirements":{"currently_due":["external_account"],"past_due":[]}}`
		switch r.URL.Path {
		case "/v1/accounts":
			seen = append(seen, fmt.Sprintf("accounts type=%s country=%s transfers=%s key=%t auth=%s", form.Get("type"), form.Get("country"),
				form.Get("capabilities[transfers][requested]"), r.Header.Get("Idempotency-Key") != "", r.Header.Get("Authorization")))
		case "/v1/account_links":
			seen = append(seen, fmt.Sprintf("links account=%s type=%s return=%s refresh=%s", form.Get("account"), form.Get("type"), form.Get("return_url"), form.Get("refresh_url")))
			reply = `{"url":"https://connect.stripe.test/l/1","expires_at":1893456000}`
		}
		return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(reply)), Request: r}, nil
	})}
	ctx := context.Background()
	p := designerIn(t, e, "connect-real", "GB")
	link, err := e.s.StartConnectOnboarding(ctx, p, "", "")
	if err != nil || link.URL != "https://connect.stripe.test/l/1" || link.ExpiresAt.Unix() != 1893456000 {
		t.Fatalf("link %+v %v", link, err)
	}
	want := []string{
		"accounts type=express country=GB transfers=true key=true auth=Bearer sk_test_orders",
		"links account=acct_real_1 type=account_onboarding return=https://apparule.test/dashboard/settings/payout?connect=return refresh=https://apparule.test/dashboard/settings/payout?connect=refresh",
	}
	if !reflect.DeepEqual(seen, want) {
		t.Fatalf("requests:\n%v\nwant\n%v", seen, want)
	}
}

func accountUpdated(id string, active bool) string {
	caps := "inactive"
	if active {
		caps = "active"
	}
	return fmt.Sprintf(`{"id":%q,"type":"account.updated","account":"acct_test_1","data":{"object":{"id":"acct_test_1","details_submitted":true,"payouts_enabled":%t,"capabilities":{"transfers":%q},"requirements":{"currently_due":[],"past_due":[]}}}}`, id, active, caps)
}

// The designer is told once, when payouts turn on: not on a repeat event, and
// not while the account is still being checked.
func TestConnectTellsTheDesignerWhenPayoutsTurnOn(t *testing.T) {
	e, _ := stripeOrders(t)
	fake := &fakeConnect{}
	e.s.Connect = fake
	ctx := context.Background()
	us := designerIn(t, e, "connect-notify", "US")
	if _, err := e.s.StartConnectOnboarding(ctx, us, "", ""); err != nil {
		t.Fatal(err)
	}
	send := func(event string) {
		t.Helper()
		if err := e.s.ReceiveStripeWebhook(ctx, []byte(event), stripeSignature([]byte(event), stripeWebhookSecret, time.Now())); err != nil {
			t.Fatal(err)
		}
	}
	ready := func() (n int) {
		for _, m := range e.outbox(t, kafka.EventNotificationsCreated) {
			if m["kind"] == "payout_ready" && m["account_id"] == us.AccountID {
				ref, _ := m["ref"].(map[string]any)
				recipient, _ := m["recipient"].(map[string]any)
				if ref["kind"] != "account" || recipient["email"] != "connect-notify@example.com" {
					t.Fatalf("notification %v", m)
				}
				n++
			}
		}
		return n
	}
	send(accountUpdated("evt_n_1", false))
	if n := ready(); n != 0 {
		t.Fatalf("told before payouts were on: %d", n)
	}
	send(accountUpdated("evt_n_2", true))
	if n := ready(); n != 1 {
		t.Fatalf("told %d times when payouts turned on", n)
	}
	send(accountUpdated("evt_n_3", true))
	if n := ready(); n != 0 {
		t.Fatalf("told again by a repeat event: %d", n)
	}
	// The row the activity sheet lists.
	var rows int
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		return tx.QueryRow(ctx, `SELECT count(*) FROM notification WHERE account_id = $1 AND kind = 'payout_ready'`, us.AccountID).Scan(&rows)
	})
	if rows != 1 {
		t.Fatalf("%d activity rows", rows)
	}
}

func TestConnectDashboardLink(t *testing.T) {
	e, _ := stripeOrders(t)
	fake := &fakeConnect{}
	e.s.Connect = fake
	ctx := context.Background()
	us := designerIn(t, e, "connect-dash", "US")
	if _, err := e.s.ConnectDashboardLink(ctx, us); code(err) != "connect_not_started" {
		t.Fatalf("before an account exists: %v", err)
	}
	if _, err := e.s.StartConnectOnboarding(ctx, us, "", ""); err != nil {
		t.Fatal(err)
	}
	link, err := e.s.ConnectDashboardLink(ctx, us)
	if err != nil || link.URL != "https://connect.stripe.test/express/acct_test_1" {
		t.Fatalf("link %+v %v", link, err)
	}
	fake.dashboard = &service.StripeStatusError{Status: 400}
	if _, err := e.s.ConnectDashboardLink(ctx, us); code(err) != "dashboard_unavailable" {
		t.Fatalf("before onboarding is done: %v", err)
	}
	fake.dashboard = fmt.Errorf("down")
	if _, err := e.s.ConnectDashboardLink(ctx, us); code(err) != "provider_unavailable" {
		t.Fatalf("Stripe down: %v", err)
	}
}

// A designer's Stripe account goes with the Apparule account: deleted when
// empty, rejected when Stripe will not delete it, let go when it holds funds,
// and the account waits for the next sweep when Stripe cannot be told.
func TestConnectAccountIsClosedWhenTheDesignerDeletesTheirAccount(t *testing.T) {
	for _, tc := range []struct {
		name      string
		funds     bool
		deleteErr error
		outcome   string
		calls     string
	}{
		{"empty is deleted", false, nil, "deleted", "balance acct_test_1,delete acct_test_1"},
		{"refused deletion is rejected", false, &service.StripeStatusError{Status: 400}, "rejected", "balance acct_test_1,delete acct_test_1,reject acct_test_1"},
		{"funds are let go", true, nil, "detached", "balance acct_test_1"},
		{"already gone", false, &service.StripeStatusError{Status: 404}, "absent", "balance acct_test_1,delete acct_test_1"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			e := signinSetup(t)
			e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_orders", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
			e.s.Config.Ads.PublicWebURL = "https://apparule.test"
			fake := &fakeConnect{funds: tc.funds, deleteErr: tc.deleteErr}
			e.s.Connect = fake
			p := designerIn(t, e.env, "connect-close", "GB")
			if _, err := e.s.StartConnectOnboarding(context.Background(), p, "", ""); err != nil {
				t.Fatal(err)
			}
			e.deleteAndAge(t, p)
			if err := e.sweeper().Retention(context.Background()); err != nil {
				t.Fatal(err)
			}
			if got := strings.Join(fake.calls, ","); got != tc.calls {
				t.Fatalf("calls %q, want %q", got, tc.calls)
			}
			if n := e.one(t, `SELECT count(*) FROM designer_profile WHERE stripe_account_id IS NOT NULL`); n != 0 {
				t.Fatalf("%d profiles still name a Stripe account", n)
			}
			if n := e.one(t, `SELECT count(*) FROM account WHERE id = $1 AND display_name <> 'Deleted user'`, p.AccountID); n != 0 {
				t.Fatalf("the account was not purged (%s)", tc.outcome)
			}
		})
	}
}

func TestConnectAccountHoldsTheDeletionWhileStripeCannotBeTold(t *testing.T) {
	e := signinSetup(t)
	e.s.Config.Ads.Stripe = config.Stripe{SecretKey: "sk_test_orders", WebhookSecret: stripeWebhookSecret, APIBase: "https://api.stripe.test"}
	e.s.Config.Ads.PublicWebURL = "https://apparule.test"
	fake := &fakeConnect{deleteErr: fmt.Errorf("Stripe request failed")}
	e.s.Connect = fake
	ctx := context.Background()
	p := designerIn(t, e.env, "connect-held", "GB")
	if _, err := e.s.StartConnectOnboarding(ctx, p, "", ""); err != nil {
		t.Fatal(err)
	}
	e.deleteAndAge(t, p)
	if err := e.sweeper().Retention(ctx); err == nil {
		t.Fatal("a sweep that could not close the Stripe account reported success")
	}
	if n := e.one(t, `SELECT count(*) FROM designer_profile WHERE stripe_account_id = 'acct_test_1'`); n != 1 {
		t.Fatal("the reference to the Stripe account was lost while Stripe was unreachable")
	}
	if n := e.one(t, `SELECT count(*) FROM account WHERE id = $1`, p.AccountID); n != 1 {
		t.Fatal("the account was purged before its Stripe account was closed")
	}
	fake.deleteErr = nil
	if err := e.sweeper().Retention(ctx); err != nil {
		t.Fatal(err)
	}
	if n := e.one(t, `SELECT count(*) FROM designer_profile WHERE stripe_account_id IS NOT NULL`); n != 0 {
		t.Fatal("the next sweep did not close it")
	}
}

// The real client reads the connected account's own balance, deletes with
// DELETE, and asks for a login link and a rejection the way Stripe documents.
func TestConnectClientClosesAsStripeDocuments(t *testing.T) {
	e, _ := stripeOrders(t)
	var seen []string
	e.s.StripeHTTPClient = &http.Client{Transport: roundTrip(func(r *http.Request) (*http.Response, error) {
		form := url.Values{}
		if r.Body != nil {
			b, _ := io.ReadAll(r.Body)
			form, _ = url.ParseQuery(string(b))
		}
		reply := `{}`
		switch {
		case r.URL.Path == "/v1/balance":
			reply = `{"available":[{"amount":0,"currency":"gbp"}],"pending":[{"amount":0,"currency":"gbp"}]}`
		case r.Method == http.MethodDelete:
			reply = `{"id":"acct_x","deleted":true}`
		case strings.HasSuffix(r.URL.Path, "/login_links"):
			reply = `{"url":"https://connect.stripe.test/express/x"}`
		}
		seen = append(seen, fmt.Sprintf("%s %s as=%q reason=%q", r.Method, r.URL.Path, r.Header.Get("Stripe-Account"), form.Get("reason")))
		return &http.Response{StatusCode: 200, Header: http.Header{}, Body: io.NopCloser(strings.NewReader(reply)), Request: r}, nil
	})}
	ctx := context.Background()
	if _, err := e.s.CloseConnectAccount(ctx, "acct_x"); err != nil {
		t.Fatal(err)
	}
	want := []string{`GET /v1/balance as="acct_x" reason=""`, `DELETE /v1/accounts/acct_x as="" reason=""`}
	if !reflect.DeepEqual(seen, want) {
		t.Fatalf("requests:\n%v\nwant\n%v", seen, want)
	}
}
