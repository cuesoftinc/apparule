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
	if _, err := e.s.EnableDesigner(context.Background(), p, "Connect "+uid, ""); err != nil {
		t.Fatal(err)
	}
	p = e.refresh(t, p)
	e.system(t, func(ctx context.Context, tx pgx.Tx) error {
		_, err := tx.Exec(ctx, `UPDATE account SET profile_location = jsonb_build_object('city', 'X', 'state', '', 'country', $2::text) WHERE id = $1`, p.AccountID, country)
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
